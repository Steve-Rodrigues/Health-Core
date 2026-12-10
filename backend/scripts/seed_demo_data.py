#fills a real account with ~10 weeks of believable history so the app has something to show in a demo
#the account must already exist-- register it in the app first (and ideally do the survey + pick a program there too)
#run from backend/:
#   python scripts/seed_demo_data.py --email you@example.com --dry-run   -> shows what it would add, saves nothing
#   python scripts/seed_demo_data.py --email you@example.com             -> saves it
#   python scripts/seed_demo_data.py --email you@example.com --reset     -> wipes that account's logged data first, then saves
#it only ever touches the one account you name. Today is left empty on purpose so you can log a workout/sleep live
import argparse
import random
import sys
from datetime import date, datetime, time, timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1])) #lets us import app.* when run as a script

from sqlalchemy import delete, func, select
from app.database import SessionLocal
from app.models import (Body_Weight, Exercise, Meal, Personal_Record, Program, Program_Exercise,
                        Program_Exercise_Override, Sleep, User, User_Goal_Nutrition, User_Program,
                        Workout, Workout_Set)

WEEKS = 10 #heat map on the home screen covers 70 days
SLEEP_DAYS = 35
MEAL_DAYS = 30

#weekdays (Mon=0) the fake user lifts on, by how many days the program has
LIFT_WEEKDAYS = {1: [2], 2: [1, 3], 3: [0, 2, 4], 4: [0, 1, 3, 4], 5: [0, 1, 2, 3, 4], 6: [0, 1, 2, 3, 4, 5]}

#(name, protein, carbs, fat) for one normal portion
MEALS = {
    'breakfast': [('Greek Yogurt Parfait', 25, 45, 8), ('Scrambled Eggs & Toast', 28, 30, 20),
                  ('Protein Oatmeal', 32, 60, 10), ('Bagel with Cream Cheese', 12, 56, 16),
                  ('Breakfast Burrito', 30, 42, 22)],
    'lunch': [('Chicken Burrito Bowl', 45, 70, 18), ('Turkey Sandwich', 35, 48, 14),
              ('Chicken Caesar Salad', 40, 20, 28), ('Salmon Poke Bowl', 35, 65, 15),
              ('Grilled Chicken Wrap', 38, 45, 16)],
    'dinner': [('Salmon, Rice & Broccoli', 40, 60, 22), ('Steak & Potatoes', 50, 45, 25),
               ('Spaghetti with Meat Sauce', 35, 85, 20), ('Chicken Stir Fry', 42, 65, 15),
               ('Homemade Burgers', 38, 40, 30)],
    'snack': [('Protein Shake', 25, 8, 3), ('Apple & Peanut Butter', 7, 28, 16), ('Protein Bar', 20, 24, 8),
              ('Trail Mix', 6, 18, 14), ('Cottage Cheese', 24, 8, 5)],
}
MEAL_HOURS = {'breakfast': (7, 9), 'lunch': (12, 13), 'dinner': (18, 19), 'snack': (15, 21)}
SLEEP_NOTES = ['Woke up once', 'Felt rested', 'Late night studying', 'Slept great', 'Hard to fall asleep']
WORKOUT_NOTES = ['Felt strong today', 'Low energy, still got it done', 'Great pump', 'Short on time', None, None, None]

#starting working weight in lb by equipment, before progress is added
BASE_WEIGHT = {'barbell': (95, 185), 'dumbbell': (25, 50), 'kettlebells': (25, 45), 'cable': (40, 90),
               'machine': (70, 150), 'e-z curl bar': (40, 70), 'medicine ball': (10, 20), 'exercise ball': (0, 0),
               'bands': (0, 0), 'body only': (0, 0)}


def local_dt(day, hour, minute=0):
    #timezone-aware datetime in this computer's timezone so it matches what the app sends
    return datetime.combine(day, time(hour, minute)).astimezone()


def round_weight(weight, equipment):
    step = 2.5 if equipment in ('dumbbell', 'kettlebells') else 5
    return round(weight / step) * step


def find_or_pick_program(db, user):
    user_program = db.scalar(select(User_Program).where(User_Program.user_id == user.id))
    if user_program is not None:
        return user_program, False
    #no program picked in the app yet so give them a reasonable gym program
    days = user.workouts_per_week_goal or 4
    candidates = db.scalars(select(Program).where(Program.equipment_level == 'gym',
                                                  Program.difficulty == 'intermediate')).all()
    if not candidates:
        candidates = db.scalars(select(Program)).all()
    if not candidates:
        sys.exit('No programs in the database-- run scripts/seed_programs.py first')
    program = min(candidates, key=lambda p: abs(p.number_of_days - days))
    user_program = User_Program(user_id=user.id, program_id=program.id, goal=program.goal,
                                experience_level=program.difficulty, days_available=program.number_of_days, current_day=0)
    db.add(user_program)
    db.flush()
    return user_program, True


def day_exercises(db, user_program, day):
    #the exercises for one program day, with any swaps the user made applied
    rows = db.execute(select(Program_Exercise, Exercise)
                      .join(Exercise, Program_Exercise.exercise_id == Exercise.id)
                      .where(Program_Exercise.program_id == user_program.program_id, Program_Exercise.day == day)
                      .order_by(Program_Exercise.order)).all()
    overrides = {o.order: o.exercise_id for o in db.scalars(select(Program_Exercise_Override).where(
        Program_Exercise_Override.user_program_id == user_program.id, Program_Exercise_Override.day == day)).all()}
    result = []
    for planned, exercise in rows:
        if planned.order in overrides:
            exercise = db.get(Exercise, overrides[planned.order]) or exercise
        result.append((exercise, planned.sets, planned.reps))
    return result


def seed_workouts(db, user, user_program, today, rng):
    program = db.get(Program, user_program.program_id)
    weekdays = LIFT_WEEKDAYS.get(program.number_of_days, LIFT_WEEKDAYS[4])
    first = today - timedelta(days=WEEKS * 7)
    lift_days = [first + timedelta(days=i) for i in range((today - first).days)
                 if (first + timedelta(days=i)).weekday() in weekdays]
    #miss a few older sessions so it looks real-- keep the last 2 weeks perfect
    lift_days = [d for d in lift_days if (today - d).days <= 14 or rng.random() > 0.12]

    base, times_done, best = {}, {}, {} #per exercise: starting weight, sessions so far, best (e1rm, weight, reps, when)
    program_day, n_workouts, n_sets = 0, 0, 0
    for day in lift_days:
        program_day = program_day % program.number_of_days + 1
        started = local_dt(day, rng.choice([6, 7, 16, 17, 18]), rng.choice([0, 15, 30, 45]))
        workout = Workout(user_id=user.id, program_id=program.id, day=program_day, started_at=started,
                          notes=rng.choice(WORKOUT_NOTES))
        db.add(workout)
        db.flush()
        clock = started
        for exercise, sets, reps in day_exercises(db, user_program, program_day):
            equipment = (exercise.equipment or 'body only').lower()
            if exercise.id not in base:
                low, high = BASE_WEIGHT.get(equipment, (20, 60))
                if (exercise.mechanic or '') == 'isolation':
                    high = low + (high - low) // 2 #accessories start lighter
                base[exercise.id] = rng.uniform(low, high)
            sessions = times_done.get(exercise.id, 0)
            weight = round_weight(base[exercise.id] * (1 + 0.025 * sessions), equipment) if base[exercise.id] else 0
            times_done[exercise.id] = sessions + 1
            for set_number in range(sets):
                done_reps = reps if set_number < sets - 1 or rng.random() > 0.3 else max(1, reps - rng.randint(1, 2))
                db.add(Workout_Set(workout_id=workout.id, exercise_id=exercise.id, sets=1, reps=done_reps, weight=weight))
                n_sets += 1
                clock += timedelta(minutes=rng.randint(2, 4))
                e1rm = weight * (1 + done_reps / 30)
                if exercise.id not in best or e1rm > best[exercise.id][0]:
                    best[exercise.id] = (e1rm, weight, done_reps, clock)
        workout.completed_at = max(clock, started + timedelta(minutes=35)) + timedelta(minutes=rng.randint(0, 8))
        n_workouts += 1

    for exercise_id, (_, weight, reps, when) in best.items():
        db.add(Personal_Record(user_id=user.id, exercise_id=exercise_id, weight=weight, reps=reps, achieved_at=when))
    user_program.current_day = program_day #next start-workout continues the cycle from here
    return program, n_workouts, n_sets, len(best)


def seed_meals(db, user, today, rng):
    goal = db.scalar(select(User_Goal_Nutrition).where(User_Goal_Nutrition.user_id == user.id))
    if goal is None:
        goal = User_Goal_Nutrition(user_id=user.id, calories_goal=2300, protein_goal=160, carbs_goal=240, fat_goal=75)
        db.add(goal)
    scale = min(1.6, max(0.8, goal.calories_goal / 2000)) #bigger goal -> bigger portions
    count = 0
    for offset in range(MEAL_DAYS, -1, -1):
        day = today - timedelta(days=offset)
        types = ['breakfast', 'lunch'] if offset == 0 else ['breakfast', 'lunch', 'dinner']
        if offset and rng.random() < 0.7:
            types.append('snack')
        for meal_type in types:
            name, p, c, f = rng.choice(MEALS[meal_type])
            portion = scale * rng.uniform(0.85, 1.15)
            p, c, f = round(p * portion), round(c * portion), round(f * portion)
            low, high = MEAL_HOURS[meal_type]
            db.add(Meal(user_id=user.id, meal_date=day, meal_name=name, meal_type=meal_type,
                        protein=p, carbs=c, fat=f, calories=4 * p + 4 * c + 9 * f,
                        created_at=local_dt(day, rng.randint(low, high), rng.randint(0, 59))))
            count += 1
    return count


def seed_sleep(db, user, today, rng):
    if user.sleep_goal is None:
        user.sleep_goal = 8
    count = 0
    for offset in range(SLEEP_DAYS, 0, -1): #today left out so you can log it live
        day = today - timedelta(days=offset)
        if offset > 14 and rng.random() < 0.1:
            continue #a few forgotten nights, but the recent streak stays unbroken
        weekend = day.weekday() in (5, 6)
        bed = datetime.combine(day - timedelta(days=1), time(23, 0)) + timedelta(minutes=rng.randint(-45, 70) + (45 if weekend else 0))
        wake = datetime.combine(day, time(7, 0)) + timedelta(minutes=rng.randint(-30, 35) + (75 if weekend else 0))
        minutes = int((wake - bed).total_seconds() // 60)
        hours = minutes / 60
        quality = 5 if hours >= 8.3 else 4 if hours >= 7.5 else 3 if hours >= 6.8 else 2
        quality = max(1, min(5, quality + rng.choice([-1, 0, 0, 0, 1])))
        db.add(Sleep(user_id=user.id, sleep_date=day, bed_time=bed.time(), wake_time=wake.time(),
                     duration_mins=minutes, quality=quality,
                     notes=rng.choice(SLEEP_NOTES) if rng.random() < 0.25 else None))
        count += 1
    return count


def seed_body_weight(db, user, today, rng):
    end = user.current_weight or 180.0
    goal = user.goal_weight or end - 10
    direction = 1 if goal > end else -1
    start = end - direction * 0.35 * WEEKS #walks toward the goal ~0.35 lb a week and lands on their current weight
    days = list(range(WEEKS * 7, -1, -3))
    count = 0
    for i, offset in enumerate(days):
        progress = i / (len(days) - 1)
        noise = 0 if offset == days[-1] else rng.uniform(-0.8, 0.8)
        weight = round(start + (end - start) * progress + noise, 1)
        db.add(Body_Weight(user_id=user.id, weight=weight,
                           logged_at=local_dt(today - timedelta(days=offset), 7, rng.randint(0, 40))))
        count += 1
    user.current_weight = end
    return count


def wipe_logged_data(db, user_id):
    #same tables the in-app "clear data" uses, minus the program, goals and profile
    workout_ids = select(Workout.id).where(Workout.user_id == user_id)
    db.execute(delete(Workout_Set).where(Workout_Set.workout_id.in_(workout_ids)))
    for table in (Workout, Personal_Record, Meal, Sleep, Body_Weight):
        db.execute(delete(table).where(table.user_id == user_id))


def has_logged_data(db, user_id):
    return any(db.scalar(select(func.count()).select_from(t).where(t.user_id == user_id))
               for t in (Workout, Meal, Sleep, Body_Weight, Personal_Record))


def main():
    parser = argparse.ArgumentParser(description='Fill one account with demo history')
    parser.add_argument('--email', required=True, help='email of an account already registered in the app')
    parser.add_argument('--reset', action='store_true', help="delete this account's logged data first")
    parser.add_argument('--dry-run', action='store_true', help='show what would be added without saving')
    parser.add_argument('--seed', type=int, default=None, help='random seed, for repeatable data')
    args = parser.parse_args()

    rng = random.Random(args.seed)
    today = date.today()
    db = SessionLocal()
    try:
        user = db.scalar(select(User).where(func.lower(User.email) == args.email.lower()))
        if user is None:
            sys.exit(f'No account with email {args.email}-- register it in the app first')
        if has_logged_data(db, user.id):
            if not args.reset:
                sys.exit('That account already has logged data. Rerun with --reset to wipe it and reseed.')
            wipe_logged_data(db, user.id)
            print('Wiped existing workouts, PRs, meals, sleep and body weight for this account')

        #fill any survey answers they skipped so every screen has numbers
        user.height = user.height or 178
        user.workouts_per_week_goal = user.workouts_per_week_goal or 4

        user_program, picked = find_or_pick_program(db, user)
        program, n_workouts, n_sets, n_prs = seed_workouts(db, user, user_program, today, rng)
        n_meals = seed_meals(db, user, today, rng)
        n_sleep = seed_sleep(db, user, today, rng)
        n_weights = seed_body_weight(db, user, today, rng)

        print(f'Program: {program.name} ({program.number_of_days} days/week)' + (' -- picked for you' if picked else ''))
        print(f'{n_workouts} workouts, {n_sets} sets, {n_prs} PRs')
        print(f'{n_meals} meals over the last {MEAL_DAYS} days (today has breakfast + lunch)')
        print(f'{n_sleep} nights of sleep (today left empty)')
        print(f'{n_weights} body weight entries')
        if args.dry_run:
            db.rollback()
            print('Dry run: nothing was saved')
        else:
            db.commit()
            print(f'Saved to {args.email}')
    except Exception:
        db.rollback()
        raise
    finally:
        db.close()


if __name__ == '__main__':
    main()
