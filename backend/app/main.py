from datetime import date, time, datetime, timedelta
from uuid import UUID

from app.auth_dependency import get_curr_user
from fastapi import FastAPI, Depends, Request, Response, HTTPException, status
from fastapi.middleware.cors import CORSMiddleware
from app.config import settings
from sqlalchemy.orm import Session
from sqlalchemy.exc import IntegrityError
from sqlalchemy import Date, cast, select, func, exists, delete
from statistics import median, pstdev
from app.schemas import User_Signup_In, User_Signup_Out, User_Login_Out, User_Profile_Survey, User_Goals_Update, Nutrition_Summary_Out, Create_Meal_Out, Create_Meal_In, Create_Nutrition_Goal_In, Create_Nutrition_Goal_Out, Log_Sleep_In, Log_Sleep_Out,Start_Workout_Out ,Exercise_Data_In,Exercise_Data_Out, Workout_Summary_Out, Finalize_Workout_In,Top_3_Programs_Out,Survey_Results_In, Program_In, My_Program_Out, Manually_Enter_Barcode_Food_In, Logging_Barcode_Food_Out, Log_Meal_In,Scan_Barcode_Food_Out,Send_Weekly_Lifts_Out,Newest_PRs,Week_Workout_Out,Most_Common_Meals,Program_Summary_Out,Exercise_List_Out,Personal_Record_In,Finish_Workout_In,Start_Workout_In, Body_Weight_In, Body_Weight_Out, Workout_History_Out, Swap_Exercise_In, Search_Meal_In, Search_Meal_Out, Send_Workouts_Welcome_Out, Send_Sleep_Welcome_Out, Sleep_30_Days, Sleep_Array_30_Days, Sleep_Summary_Out
from app.database import get_db #dependency for db operations(creates a session) and gives us user id from token payload
from app.models import User, Meal, User_Goal_Nutrition, Sleep, Workout, Exercise, Program_Exercise, Program, User_Program, Workout_Set, Barcode_Cache, Personal_Record, Body_Weight, Program_Exercise_Override
from app.helper_funcs import get_nutrition_stats, get_equipment_level, score_program, Experience_Buckets, Equipment_Buckets, normalize_barcode, fetch_barcode, close_stale_workouts
from sqlalchemy.exc import IntegrityError, SQLAlchemyError


app = FastAPI()

#allows the flutter web app (served from a different localhost port) to call the api because we are running over browser during testing
app.add_middleware(
    CORSMiddleware,
    allow_origin_regex=r"http://(localhost|127\.0\.0\.1)(:\d+)?",
    allow_methods=["*"],
    allow_headers=["*"],
)

@app.get('/')
def test():
    return {'msg': "Success"}

#************************ Signup / Login / Onboarding *****************************

#signup route-- creates a User in the DB with id from jwt and the email they signed up with
@app.post('/users/signup', response_model=User_Signup_Out, status_code=status.HTTP_201_CREATED)
def signup(body: User_Signup_In, db: Session = Depends(get_db), user_id: UUID = Depends(get_curr_user)):
    if db.scalars(select(User).where(User.id == user_id)).first():
        raise HTTPException(status_code = status.HTTP_409_CONFLICT, detail="User already exists in the database")
    user = User(id=user_id, email=body.email) #creating user obj
    db.add(user)
    try:
        db.commit()
    except IntegrityError:
        db.rollback() #sets the Session back for next db connection
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Email is already in use") #db rejects the email b/c not unique
    db.refresh(user) #get finalized user to return
    return user
#login route-- returns the user info if its in the db so frontend can move to dashboard
@app.get('/users/me', response_model=User_Login_Out, status_code=status.HTTP_200_OK)
def get_profile(user_id:UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    user = db.scalar(select(User).where(User.id == user_id))
    if not user:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="User not found")
    return user

#endpoint to clear all user data but keep the account
@app.delete('/users/data', status_code=status.HTTP_200_OK)
def clear_user_data(user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    user = db.scalar(select(User).where(User.id == user_id))
    if user is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="User not found")
    try:
        db.execute(
            delete(Workout_Set).where(
                Workout_Set.workout_id.in_(
                    select(Workout.id).where(Workout.user_id == user_id)
                )
            )
        )
        db.execute(
            delete(Program_Exercise_Override).where(
                Program_Exercise_Override.user_program_id.in_(
                    select(User_Program.id).where(User_Program.user_id == user_id)
                )
            )
        )
        db.execute(delete(Workout).where(Workout.user_id == user_id))
        db.execute(delete(User_Program).where(User_Program.user_id == user_id))
        db.execute(delete(Personal_Record).where(Personal_Record.user_id == user_id))
        db.execute(delete(Meal).where(Meal.user_id == user_id))
        db.execute(delete(User_Goal_Nutrition).where(User_Goal_Nutrition.user_id == user_id))
        db.execute(delete(Sleep).where(Sleep.user_id == user_id))
        db.execute(delete(Body_Weight).where(Body_Weight.user_id == user_id))

        user.current_weight = None
        user.height = None
        user.goal_weight = None
        user.workouts_per_week_goal = None
        user.sleep_goal = None
        db.commit()
    except SQLAlchemyError as error:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Could not clear user data",
        ) from error
    return {"status": "success", "message": "User data cleared; account retained"}

#profile onboarding survey results
@app.post('/users/welcome-survey', response_model=User_Login_Out)
def onboardSurvey(body: User_Profile_Survey, db: Session= Depends(get_db), user_id: UUID = Depends(get_curr_user)):
    user = db.scalar(select(User).where(User.id == user_id))
    if not user: 
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="User not found")
    user.current_weight = body.current_weight
    user.goal_weight = body.goal_weight
    user.workouts_per_week_goal = body.workouts_per_week_goal
    user.sleep_goal = body.sleep_goal
    user.height = body.height
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Does not follow database constraints")

    db.refresh(user)
    return user

#updating the user's personal goals 
@app.put('/users/update-goals', status_code=status.HTTP_200_OK)
def update_goals(body: User_Goals_Update, db: Session = Depends(get_db), user_id: UUID = Depends(get_curr_user)):
    user = db.scalar(select(User).where(User.id==user_id))
    if not user: raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="User not found")
    user.current_weight = body.current_weight
    user.goal_weight = body.goal_weight
    user.workouts_per_week_goal = body.workouts_per_week_goal
    user.sleep_goal = body.sleep_goal
    user.height = body.height
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Could not update")
    return {"status": "success"}
# *********************** Nutrition Section ******************************

#Nutrition summary page by day from our calender switch buttons
#pass in date as a query parameter to this route from frontend
@app.get('/nutrition/summary', response_model=Nutrition_Summary_Out)
def get_nutrition_summary(day:date, user_id: UUID = Depends(get_curr_user), db: Session=Depends(get_db)):
    user_goals = db.scalar(select(User_Goal_Nutrition).where(User_Goal_Nutrition.user_id==user_id))
    all_meals_day = db.scalars(select(Meal).where(Meal.user_id==user_id, Meal.meal_date==day).order_by(Meal.created_at)).all() #grabs all meals for the chosen day
    ##Get total count for each macro from the meals eaten that day
    macros={'calories':sum(meal.calories for meal in all_meals_day), 
            'protein':sum(meal.protein for meal in all_meals_day), 
            'carbs':sum(meal.carbs for meal in all_meals_day), 
            'fat':sum(meal.fat for meal in all_meals_day)}
    #nothing to display in this case
    if user_goals is None:
        return {
            "date": day,
            "macros_consumed_counts": macros,
            "macro_goals": None,
            "macro_consumed_percentage": None,
            "macro_score": None,
        }
    ##Get goal of each macro
    macro_goals = {'calories':user_goals.calories_goal, 'protein':user_goals.protein_goal,'carbs':user_goals.carbs_goal,'fat':user_goals.fat_goal}
    ##Get progress made on goal based on what was done for each macro
    macro_progress_percent = {'calories':get_nutrition_stats(macros['calories'],user_goals.calories_goal), 
                      'protein':get_nutrition_stats(macros['protein'], user_goals.protein_goal), 
                      'carbs':get_nutrition_stats(macros['carbs'],user_goals.carbs_goal), 
                      'fat':get_nutrition_stats(macros['fat'],user_goals.fat_goal)}
    total_progress_percent = round(sum(macro_progress_percent.values())/len(macro_progress_percent), 1) #computes score as percentage for all macros
    return_data = {
        'date': day,
        'macros_consumed_counts': macros,
        'macro_goals': macro_goals,
        'macro_consumed_percentage': macro_progress_percent,
        'macro_score': total_progress_percent
    }
    return return_data

#endpoint to give the user their top 5 most common meals for a quick add feature so they dont need to type them out each time
@app.get('/nutrition/most-common', response_model=Most_Common_Meals)
def get_most_common_meals(user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    most_common = {'meals':[]} #holds the meals in an array of objects
    #getting the meals-- to change how many just change the limit at the end of the query
    #we get the most common meal names first and then get the macros for each one after
    top_meal_names = db.execute(select(func.lower(Meal.meal_name).label('meal_name'),func.count().label('meal_count'))
                           .where(Meal.user_id==user_id)
                           .group_by(func.lower(Meal.meal_name))
                           .order_by(func.count().desc())
                           .limit(5)).all()
    meal_names = [meal.meal_name for meal in top_meal_names] #holds the meal names for the next query
    top_meals = db.scalars(select(Meal)
                           .where(Meal.user_id==user_id, func.lower(Meal.meal_name).in_(meal_names))
                           .distinct(func.lower(Meal.meal_name))).all() #grabs the 5 meals using the names
    for meal in top_meals:
        most_common['meals'].append({
            'meal_date': meal.meal_date,
            'created_at': meal.created_at,
            'meal_name': meal.meal_name,
            'calories': meal.calories,
            'protein': meal.protein,
            'carbs': meal.carbs,
            'fat': meal.fat
        }) #adds each meal to the obj
    return most_common
    
#endpoint to add a meal from user
@app.post('/nutrition/create-meal', response_model=Create_Meal_Out, status_code=status.HTTP_201_CREATED)
def create_meal(body: Create_Meal_In, user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    meal = Meal(meal_name=body.meal_name, protein=body.protein, carbs=body.carbs, calories=body.calories, fat=body.fat, meal_type=body.meal_type, meal_date=date.today(),user_id=user_id)
    try:
        db.add(meal)
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Could not add meal")
    db.refresh(meal)
    return meal
#endpoint to create nutrition goals-- PUT so it just adds whatever is there, checks if alr an entry first to update
@app.put('/nutrition/goal', response_model=Create_Nutrition_Goal_Out, status_code=status.HTTP_200_OK)
def nutrition_goal(body: Create_Nutrition_Goal_In, user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    nutrition_goal = db.scalar(select(User_Goal_Nutrition).where(User_Goal_Nutrition.user_id == user_id))
    #not previous entry, so we create a db entry using request body data
    if not nutrition_goal:
        nutrition_goal = User_Goal_Nutrition(protein_goal=body.protein_goal,carbs_goal=body.carbs_goal,fat_goal=body.fat_goal,calories_goal=body.calories_goal,user_id=user_id)
        try:
            db.add(nutrition_goal)
            db.commit()
        except IntegrityError:
            db.rollback()
            raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Could not add user goal")
    else:
        nutrition_goal.calories_goal = body.calories_goal
        nutrition_goal.carbs_goal = body.carbs_goal
        nutrition_goal.fat_goal = body.fat_goal
        nutrition_goal.protein_goal = body.protein_goal
        db.commit()
    db.refresh(nutrition_goal)
    return nutrition_goal
#endpoint for the user to search for meals that they have eaten before-- matches by name from letters they searched
#it returns the possible matches
@app.get('/nutrition/search-meal', response_model=Search_Meal_Out)
def search_meal(meal_name: str,user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    matches = {'meals': []} #append to the list if there were matches from the db
    if meal_name.strip() == '': return matches
    possible_meals = db.scalars(select(Meal).
                                where(Meal.meal_name.ilike(f'%{meal_name.strip()}%'),Meal.user_id==user_id)
                                .order_by(Meal.created_at.desc()).limit(12)).all()
    
    seen = set() #since same meal can be used more than once we use the set for fast lookup to see if used already
    for meal in possible_meals:
        key = meal.meal_name.strip().lower() #so its generalized-- not based on the exact typing
        if key in seen: continue

        seen.add(key)
        matches['meals'].append({
            'meal_name': meal.meal_name,
            'meal_type': meal.meal_type,
            'calories': meal.calories,
            'carbs': meal.carbs,
            'fat': meal.fat,
            'protein': meal.protein
        })
    return matches

#****Barcode scanning section of nutrition ******

#endpoint to get information regarding a scanned barcode
#check if barcode in cache, if not go to the api and send back all of the recieved info along with a missing list of what was not found
@app.get('/nutrition/scan-food/{barcode}', response_model=Scan_Barcode_Food_Out)
def get_food_info_barcode(barcode:str, user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    barcode = normalize_barcode(barcode) #put barcode into our standard notation
    cached_barcode = db.scalar(select(Barcode_Cache).where(Barcode_Cache.barcode==barcode))
    processed_data = {'barcode':barcode,'name':None,'serving_size_grams':None,'calories_per_100':None,'fat_per_100':None,'carbs_per_100':None,'protein_per_100':None,'missing':[]}#object we send back to the client
    #grab from the api and store in both the db along with the return object
    if not cached_barcode:
        data = fetch_barcode(barcode) #gets the barcode using the api request
        product = data.get('product',{}) #everything we need is in the product nested dict
        #using the loop through and add-- the keys are the api keys and the values are the db cols and the return data obj keys
        api_db_matching = {'product_name':'name',
                           'serving_quantity':'serving_size_grams',
                           "carbohydrates_100g":'carbs_per_100',
                           "energy-kcal_100g":'calories_per_100',
                           "proteins_100g":'protein_per_100',
                           "fat_100g":'fat_per_100'}
        #go through and add to the return data object to then add to the db as well
        for k,v in api_db_matching.items():
            if '100' in k:
                curr_macro = product.get('nutriments',{}).get(k,-1) #macros are inside the nutriments dict
                if curr_macro != -1: processed_data[v] = curr_macro
            else:
                curr_api_val = product.get(k,-1) #if it's -1 it means its missing so we'll leave as None
                if curr_api_val != -1: 
                    processed_data[v] = curr_api_val
        #now add to the db what we have so far
        try:
            serving_size = processed_data['serving_size_grams']
            try:
                processed_data['serving_size_grams'] = float(serving_size) if serving_size is not None else None
            except (TypeError,ValueError):
                processed_data['serving_size_grams'] = None #cant convert it
            if processed_data['serving_size_grams'] is not None and processed_data['serving_size_grams'] <= 0:
                processed_data['serving_size_grams'] = None #a 0 or negative serving size would make every logged meal 0 so treat it as missing
            name = processed_data['name']
            processed_data['name'] = name.strip() if isinstance(name, str) and name.strip() else None #blank names count as missing
            enter_barcode = Barcode_Cache(barcode=barcode,name=processed_data['name'],serving_size_grams=processed_data['serving_size_grams'],calories_per_100=processed_data['calories_per_100'],protein_per_100=processed_data['protein_per_100'],fat_per_100=processed_data['fat_per_100'],carbs_per_100=processed_data['carbs_per_100'])
            db.add(enter_barcode)
            db.commit()
        except IntegrityError:
            db.rollback()
    else:
        #go through all the keys in our obj and grab from db if its in there
        #any values that are None in the end are put into missing
        for key in processed_data.keys():
            if key in ('barcode','missing'): continue #dont need these
            if getattr(cached_barcode,key,None) is not None:
                processed_data[key] = getattr(cached_barcode,key) #stores the value in the cache 
    for k,v in processed_data.items():
        if v is None: processed_data['missing'].append(k) #add to missing if still none
    return processed_data

#endpoint to manually enter the info for the missing fields from the barcode info given-- either updating or creating a db entry depending if there was enough info to create one with the barcode 
#send back the barcode, serving size, name, and 4 macros per 100 grams so they can fill in the logging screen
@app.put('/nutrition/manual-barcode/{barcode}',response_model=Logging_Barcode_Food_Out)
def manually_enter_barcode_food(barcode:str,body: Manually_Enter_Barcode_Food_In, user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    barcode = normalize_barcode(barcode)
    food = db.scalar(select(Barcode_Cache).where(Barcode_Cache.barcode==barcode))
    if food is None:
        food = Barcode_Cache(barcode=barcode)
        db.add(food)
    food.name,food.serving_size_grams,food.calories_per_100,food.protein_per_100,food.fat_per_100,food.carbs_per_100 = body.name,body.serving_size_grams,body.calories,body.protein,body.fat,body.carbs
    try:
        db.commit()
        db.refresh(food)
    except IntegrityError:
        db.rollback()
        raise HTTPException(500, 'Could not save the food')
    return food
    
#endpoint to log the food for a users meal after they submit the servings they had for a given barcoded food
#we take the barcode, servings consumed, meal type and then calculate the rest using that
@app.post('/nutrition/log-meal/{barcode}',status_code=status.HTTP_201_CREATED, response_model=Create_Meal_Out)
def log_meal(barcode: str, body:Log_Meal_In, user_id:UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    barcode = normalize_barcode(barcode) #just in case
    cached_food = db.scalar(select(Barcode_Cache).where(Barcode_Cache.barcode==barcode))
    if cached_food is None: raise HTTPException(404,'Food not in cache yet, redirecting to manual entry')
    #make sure all the macros are there for math safety
    needed_macros = [cached_food.fat_per_100,cached_food.protein_per_100,cached_food.carbs_per_100,cached_food.calories_per_100,cached_food.serving_size_grams,cached_food.name]
    if any(m is None for m in needed_macros): raise HTTPException(422,'Food is missing needed macro values')
    total_grams_consumed = cached_food.serving_size_grams * body.servings_consumed #givs the number of grams we had 
    calories = round((total_grams_consumed*cached_food.calories_per_100)/100,1)
    carbs = round((total_grams_consumed*cached_food.carbs_per_100)/100,1)
    protein = round((total_grams_consumed*cached_food.protein_per_100)/100,1)
    fat = round((total_grams_consumed*cached_food.fat_per_100)/100,1)
    meal = Meal(user_id=user_id,meal_name=cached_food.name,meal_type=body.meal_type,protein=protein,carbs=carbs,fat=fat,calories=calories)
    try:
        db.add(meal)
        db.commit()
        db.refresh(meal)
    except IntegrityError:
        db.rollback()
        raise HTTPException(500, 'Could not save meal')
    return meal


#********************************* Health Section ****************************

#endpoint to log sleep data for a given night
@app.post('/sleep/log', response_model=Log_Sleep_Out)
def log_sleep(body: Log_Sleep_In, user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    start_date_time = datetime.combine(body.wake_date, body.bed_time) #turns into datetime to get duration
    end_date_time = datetime.combine(body.wake_date, body.wake_time) #turns time into datetime to get duration
    #went to bed past midnight so the time is technically less than the end on the same day
    if start_date_time >= end_date_time:
        start_date_time -= timedelta(days=1) #moves back 1 day so the end is always bigger because cant sleep before u wake up
    duration_mins = int((end_date_time-start_date_time).total_seconds()//60)
    sleep_log = Sleep(user_id=user_id, sleep_date=body.wake_date, bed_time=body.bed_time, wake_time=body.wake_time, duration_mins=duration_mins, quality=body.quality, notes=body.notes)
    try:
        db.add(sleep_log)
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Could not create sleep record")
    db.refresh(sleep_log)
    return sleep_log
#endpoint for returning the amount of sleep in mins the user logged for the past 7 days 
#takes in a query parameter for the current date
@app.get('/welcome/sleep', response_model=Send_Sleep_Welcome_Out)
def get_sleep_stats(current_date: date, user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    seven_days_ago = current_date - timedelta(days=7) #7 days ago for the filtering for sleep data
    summary = {'sleep_history': []} #holds the results-- up to 7 days of sleep
    sleeps = db.scalars(select(Sleep)
                        .where(Sleep.user_id==user_id, Sleep.sleep_date > seven_days_ago, Sleep.sleep_date<=current_date)
                        .order_by(Sleep.sleep_date.asc())).all()
    for sleep in sleeps:
        summary['sleep_history'].append({'sleep_date':sleep.sleep_date, 'duration_hours': round(sleep.duration_mins/60,1)})
    return summary

#endpoint to delete a sleep record
@app.delete('/sleep/{sleep_id}', status_code=status.HTTP_204_NO_CONTENT)
def delete_sleep_record(sleep_id: UUID, user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    sleep = db.scalar(select(Sleep).where(Sleep.user_id==user_id, Sleep.id==sleep_id))
    if sleep is None: raise HTTPException(404, detail='Sleep record not found')
    #otherwise we delete
    try:
        db.delete(sleep)
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(500, detail='Could not delete the record')
#endpoint to return the last 30 days of sleep to the user
@app.get('/sleep/logs', response_model=Sleep_30_Days)
def get_last_30_days_sleep(end_date: date, user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    first_day = end_date - timedelta(days=30) #gets the date for 30 days ago
    all_sleeps = db.scalars(select(Sleep)
                            .where(Sleep.user_id==user_id,Sleep.sleep_date<=end_date, Sleep.sleep_date > first_day)
                            .order_by(Sleep.sleep_date.desc())).all()
    summary = {'logs': []} #going to be what we return
    for sleep in all_sleeps:
        hours = round(sleep.duration_mins / 60,2)
        summary['logs'].append({
            'id': sleep.id,
            'sleep_date': sleep.sleep_date,
            'bed_time': sleep.bed_time,
            'wake_time': sleep.wake_time,
            'quality': sleep.quality,
            'notes': sleep.notes if sleep.notes is not None else '',
            'duration_hours': hours
        })
    return summary
#endpoint to update a previous sleep record
@app.put('/sleep/{sleep_id}', response_model=Sleep_Array_30_Days)
def update_sleep_record(sleep_id: UUID, body: Log_Sleep_In, user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    sleep = db.scalar(select(Sleep).where(Sleep.user_id==user_id, Sleep.id == sleep_id))
    if sleep is None: raise HTTPException(404, detail='Sleep record does not exist')
    sleep.sleep_date = body.wake_date
    sleep.bed_time = body.bed_time
    sleep.wake_time = body.wake_time
    sleep.quality = body.quality
    sleep.notes = body.notes if body.notes is not None else ''
    #recalculate the duration the same way as log_sleep since the times may have changed
    start_date_time = datetime.combine(body.wake_date, body.bed_time)
    end_date_time = datetime.combine(body.wake_date, body.wake_time)
    if start_date_time >= end_date_time:
        start_date_time -= timedelta(days=1) #went to bed the night before
    sleep.duration_mins = int((end_date_time-start_date_time).total_seconds()//60)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, 'You already logged sleep for that date')
    db.refresh(sleep)
    #same shape as each entry in /sleep/logs
    return {
        'id': sleep.id,
        'sleep_date': sleep.sleep_date,
        'bed_time': sleep.bed_time,
        'wake_time': sleep.wake_time,
        'quality': sleep.quality,
        'notes': sleep.notes if sleep.notes is not None else '',
        'duration_hours': round(sleep.duration_mins / 60, 1)
    }

#endpoint for the sleep dashboard stats over the last 7 or 30 days (ending on current_date)
@app.get('/sleep/summary', response_model=Sleep_Summary_Out)
def get_sleep_summary(current_date: date, days: int, user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    if days not in (7, 30): raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, detail='days must be 7 or 30')
    start_date = current_date - timedelta(days=days-1) #includes current_date so 7 days = today + the 6 before it
    user = db.scalar(select(User).where(User.id==user_id))
    goal = user.sleep_goal if user is not None else None #hours, None if the user never set one
    sleeps = db.scalars(select(Sleep)
                        .where(Sleep.user_id==user_id, Sleep.sleep_date>=start_date, Sleep.sleep_date<=current_date)
                        .order_by(Sleep.sleep_date.asc())).all()
    summary = {
        'days': days,
        'start_date': start_date,
        'nights_logged': len(sleeps),
        'sleep_goal_hours': goal,
        'logging_streak': 0,
        'nights': []
    } #any stat left out stays None, which the frontend shows as --

    #streak isnt limited to the range so it gets its own query (just the dates)
    logged_dates = set(db.scalars(select(Sleep.sleep_date).where(Sleep.user_id==user_id, Sleep.sleep_date<=current_date)).all())
    day = current_date if current_date in logged_dates else current_date - timedelta(days=1) #today not logged yet doesnt break the streak
    while day in logged_dates:
        summary['logging_streak'] += 1
        day -= timedelta(days=1)

    if not sleeps: return summary #nothing logged in this range so the rest stays empty

    hours_list = [sleep.duration_mins / 60 for sleep in sleeps]
    summary['avg_duration_hours'] = round(sum(hours_list) / len(hours_list), 1)
    summary['avg_quality'] = round(sum(sleep.quality for sleep in sleeps) / len(sleeps), 1)
    if goal is not None:
        summary['nights_meeting_goal'] = sum(1 for hours in hours_list if hours >= goal)
        summary['sleep_debt_hours'] = round(sum(max(0, goal - hours) for hours in hours_list), 1) #only nights under the goal add debt

    #bed times wrap around midnight (23:30 and 00:30 should average to 00:00, not noon)
    #so anything before noon counts as the next day by adding 24 hours of mins
    bed_mins = []
    for sleep in sleeps:
        mins = sleep.bed_time.hour*60 + sleep.bed_time.minute
        if mins < 12*60: mins += 24*60
        bed_mins.append(mins)
    wake_mins = [sleep.wake_time.hour*60 + sleep.wake_time.minute for sleep in sleeps]
    avg_bed = round(sum(bed_mins) / len(bed_mins)) % (24*60) #back into a normal 0-24h time
    avg_wake = round(sum(wake_mins) / len(wake_mins))
    summary['avg_bed_time'] = f'{avg_bed//60:02d}:{avg_bed%60:02d}'
    summary['avg_wake_time'] = f'{avg_wake//60:02d}:{avg_wake%60:02d}'
    #how many mins the bed time usually strays from the average-- need 2+ nights to compare
    if len(bed_mins) >= 2: summary['bed_time_consistency_mins'] = round(pstdev(bed_mins))

    for sleep, hours in zip(sleeps, hours_list):
        summary['nights'].append({
            'sleep_date': sleep.sleep_date,
            'duration_hours': round(hours, 1),
            'quality': sleep.quality,
            'met_goal': hours >= goal if goal is not None else None
        })
    return summary
#*********************************** Lifting Section ***************************************

#displaying workouts completed this week along with the days they were completed and the total workouts to do for a visual of workouts this week
@app.get('/lifting/current-workouts', response_model=Send_Weekly_Lifts_Out)
def get_this_weeks_workouts(start_day: datetime, user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    if start_day.tzinfo is None: raise HTTPException(status_code=status.HTTP_422_UNPROCESSABLE_ENTITY, detail='start_day must include a timezone')
    end_day = start_day + timedelta(days=7) #doesnt include this day-- this is 7 days out from the weeks start (next sunday)
    week_summary = {
        'completed_lifts':0,
        'total_lifts':0,
        'completed_lift_array':[]
    } #this is the object that will be sent back to give the summary of what was done so far
    user_program = db.scalar(select(User_Program).where(User_Program.user_id==user_id)) #gets the program associated with the user
    if user_program is None: return week_summary #not enrolled in a program so everything is 0
    completed_lifts = db.scalars(select(Workout).where(Workout.user_id==user_id,Workout.program_id==user_program.program_id,Workout.completed_at.is_not(None),start_day<=Workout.completed_at,Workout.completed_at<end_day).order_by(Workout.completed_at)).all()#grabs each completed workout that is either after or on Sunday(start of week) and at most the next Saturday(before next sunday)
    #now lets fill the summary with the results of the users workouts 
    week_summary['completed_lifts'] = len(completed_lifts) #only grabbed completed workouts, so the length of the list is the number of completed workouts
    #getting the number of lifts in their program by going through User_Program and then accessing the Program table
    week_summary['total_lifts'] = user_program.program.number_of_days
    #filling in the completed lifts now with their id and the day of the week it was done 
    for lift in completed_lifts:
        week_summary['completed_lift_array'].append({
            'workout_id':lift.id,
            'day_completed': lift.completed_at
        })
    return week_summary

#start-workout endpoint
@app.post('/lifting/start-workout', response_model=Start_Workout_Out, status_code=status.HTTP_201_CREATED)
def start_workout(body: Start_Workout_In,user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    if body.day_start.tzinfo is None: raise HTTPException(422, 'Need a timezone to process the day')
    result_obj = {} #store the result in here
    user_program = db.scalar(select(User_Program).where(User_Program.user_id==user_id))
    if user_program is None: raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail='No active programs for the user')
    program = db.scalar(select(Program).where(Program.id==user_program.program_id))
    if program is None: raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail='No active programs for the user')
    close_stale_workouts(db, user_id, keep_program_id=program.id) #clear out open workouts left over from a program they switched off of
    #check if there was already a workout completed today using the midnight marker sent from frontend-- if so then dont allow to continue because only allow 1 workout per day
    same_day_lift = db.scalar(select(Workout).where(Workout.user_id==user_id,body.day_start <= Workout.completed_at))
    if same_day_lift is not None: raise HTTPException(409, 'Can not complete 2 workouts in 1 day')
    #check if there is an active workout for this program before creating another-- tests for double clicks
    workout = db.scalar(select(Workout).where(Workout.user_id==user_id, Workout.program_id==program.id, Workout.completed_at.is_(None)))
    is_new_workout = workout is None
    if is_new_workout:
        workout = Workout(user_id=user_id, program_id=program.id)
    #move to the next day for a new workout, or if the day is still 0 (no real day yet, e.g. right after choosing a program)
    if is_new_workout or user_program.current_day < 1:
        if user_program.current_day >= program.number_of_days: user_program.current_day = 1
        else: user_program.current_day += 1
    result_obj['name'], result_obj['description'], result_obj['goal'],result_obj['lift_data'] = program.name, program.description, program.goal,[]
    workout.day = user_program.current_day #holds the day in the user's workout table 
    try:
        db.add(workout)
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail='Unable to create workout')
    #getting all the exercises/sets/reps from the db for the day and program id
    all_exercises = db.execute(select(Program_Exercise,Exercise)
                               .join(Exercise, Program_Exercise.exercise_id==Exercise.id)
                               .where(Program_Exercise.program_id==program.id, Program_Exercise.day==user_program.current_day)
                               .order_by(Program_Exercise.order)).all()
    overrides = {
        item.order: item.exercise_id
        for item in db.scalars(select(Program_Exercise_Override).where(
            Program_Exercise_Override.user_program_id == user_program.id,
            Program_Exercise_Override.day == user_program.current_day,
        )).all()
    }
    for program_exercise, exercise in all_exercises:
        override_id = overrides.get(program_exercise.order)
        if override_id is not None:
            exercise = db.scalar(select(Exercise).where(Exercise.id == override_id))
            if exercise is None:
                raise HTTPException(500, 'A saved exercise replacement is no longer available')
        curr_exercise = {} #build this and append to lift_data each time-- stores {exercise, exercise_id, sets, reps}
        curr_exercise['exercise'], curr_exercise['exercise_id'], curr_exercise['sets'], curr_exercise['reps'] = exercise.name,exercise.id,program_exercise.sets,program_exercise.reps
        #get the last weight the user used for this exercise so we can give them a recommendation
        last_used_weight = db.scalar(select(Workout_Set.weight)
                                     .join(Workout,Workout.id==Workout_Set.workout_id)
                                     .where(Workout.user_id==user_id,Workout_Set.exercise_id==exercise.id,Workout_Set.sets==1)
                                     .order_by(Workout.started_at.desc())
                                     .limit(1))
        curr_exercise['recommended_weight'] = last_used_weight if not None else None #holds None if there were no sets that were not skipped (sets=0)
        result_obj['lift_data'].append(curr_exercise)
    db.refresh(workout)
    result_obj['workout_id'] = workout.id
    return result_obj

#Endpoint for when a user completes an exercise-- sends the sets/reps/weight they used. 
@app.post('/lifting/{workout_id}/finish-exercise', response_model=Exercise_Data_Out, status_code=status.HTTP_201_CREATED)
def finish_exercise(body: Exercise_Data_In,workout_id: UUID, user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    current_workout = db.scalar(select(Workout).where(Workout.id==workout_id, Workout.user_id==user_id)) #checking to see if there is an active workout
    if current_workout is None: raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail='Could not find workout with that ID')
    if current_workout.completed_at is not None: raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail='There is not an active workout to record in')
    workout_set = Workout_Set(workout_id=workout_id,exercise_id=body.exercise_id,reps=body.reps,sets=body.sets,weight=body.weight) #create the set
    db.add(workout_set) #always save the set, PR or not
    #check if it is PR by comparing estimated 1 rep maxes using the Epley formula: weight * (1 + reps/30)
    #only check pr if the set sent over was a 1 because that means the user completed it, a 0 means they did not do it
    if workout_set.sets == 1:
        current_pr = db.scalar(select(Personal_Record).where(Personal_Record.exercise_id==workout_set.exercise_id, Personal_Record.user_id==user_id))
        if current_pr is None: #first time doing this exercise so it is automatically the PR
            db.add(Personal_Record(user_id=user_id, exercise_id=workout_set.exercise_id, weight=workout_set.weight, reps=workout_set.reps))
        else:
            current_max = current_pr.weight * (1 + current_pr.reps/30)
            #new max so overwrite the old one in place
            if current_max < (workout_set.weight * (1 + workout_set.reps/30)):
                current_pr.weight = workout_set.weight
                current_pr.reps = workout_set.reps
                current_pr.achieved_at = func.now()
    try:
        db.commit() #set and PR saved together so neither is saved without the other
    except IntegrityError:
        db.rollback()
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail='Could not save set')
    db.refresh(workout_set)
    return workout_set

#Endpoint for getting the workout summary page info. Happens once the user clicks finish workout
@app.post('/lifting/{workout_id}/finish-workout', response_model= Workout_Summary_Out, status_code=status.HTTP_200_OK)
def get_workout_summary(body:Finish_Workout_In,workout_id: UUID, user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    current_workout = db.scalar(select(Workout).where(Workout.id==workout_id,Workout.user_id==user_id))
    if current_workout is None: raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail='Workout does not exist')
    if current_workout.completed_at is not None: raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail='Workout is not active')

    user_program = db.scalar(select(User_Program).where(User_Program.user_id==user_id)) #by user only so a workout started before switching programs can still be finished
    if user_program is None: raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail='Program for this workout not found')

    current_workout.completed_at = func.now() #gets the postgres version of the date, consistent to how we do the start time
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail='Could not update the workout end time')
    db.refresh(current_workout) #gets the updated current workout back with the end time
    summary_stats = {} #going to hold all of the summary stats from the workout
    workout_duration = round((current_workout.completed_at - current_workout.started_at).total_seconds() / 60,1) #gets the timedelta obj and gets the total minutes from this calculation
    summary_stats['duration'] = workout_duration
    #now get the rest through querying jumps
    all_completed_exercises = db.scalars(select(Workout_Set).where(Workout_Set.workout_id==workout_id,Workout_Set.sets==1)).all() #gets list of each exercise done
    summary_stats['number_exercises'] = len({s.exercise_id for s in all_completed_exercises})
    summary_stats['number_sets'] = sum(s.sets for s in all_completed_exercises)
    summary_stats['total_volume'] = sum(e.weight*e.reps*e.sets for e in all_completed_exercises)
    best_exercise = {} #going to hold the exercise of the day-- highest weight used {name, sets, reps, weight}
    highest_weight = max(all_completed_exercises,key=lambda x: x.weight, default=None) #finds the one with highest weight
    if highest_weight is not None:
        best_exercise['sets'],best_exercise['reps'], best_exercise['weight'] = highest_weight.sets, highest_weight.reps, highest_weight.weight
        e_name = db.scalar(select(Exercise).where(Exercise.id==highest_weight.exercise_id))
        if e_name is not None: 
            best_exercise['exercise_name'] = e_name.name
            summary_stats['best_exercise'] = best_exercise
        else: summary_stats['best_exercise'] = None
    #get the workout name and the current day and total days
    summary_stats['workout_name'],summary_stats['workout_day'],summary_stats['total_days'] = user_program.program.name,user_program.current_day,user_program.program.number_of_days

    #check if there were any PR's in this workout
    summary_stats['pr'] = []
    pr_check = db.execute(select(Exercise.name, Personal_Record.weight, Personal_Record.reps)
                          .where(Personal_Record.user_id==user_id,current_workout.started_at <= Personal_Record.achieved_at, Personal_Record.achieved_at <= current_workout.completed_at)
                          .join(Exercise, Personal_Record.exercise_id == Exercise.id)).all()
    for pr in pr_check:
        curr_pr = {'name': pr.name, 'weight':pr.weight, 'reps':pr.reps}
        summary_stats['pr'].append(curr_pr)
    return summary_stats

#endpoint for finalizing the workout-- clicking the save/finish workout button on the summary screen. Only thing being added is the optional notes section to the existing workout row in the db
@app.patch('/lifting/{workout_id}/submit-workout', status_code=status.HTTP_200_OK)
def finalize_workout(body: Finalize_Workout_In,workout_id:UUID, user_id: UUID = Depends(get_curr_user), db: Session=Depends(get_db)):
    workout = db.scalar(select(Workout).where(Workout.user_id==user_id, Workout.id==workout_id))
    if workout is None: raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail='Workout not found')
    elif workout.completed_at is None: raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail='Can not save a non-finished workout')
    if body.notes is not None:
        workout.notes = body.notes
        db.commit()
    return {"data": "success"}

#endpoint that takes in the program-creation survey results and gives the top 3 matches through a weighted algorithm
@app.post('/lifting/generate-program', response_model=Top_3_Programs_Out)
def find_program_matches(body:Survey_Results_In, user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    equipment_level = get_equipment_level(body.equipment) #stores the bracket the user is put into for their level of equipment they have available
    equipment_threshold, experience_threshold = Equipment_Buckets[equipment_level], Experience_Buckets[body.experience] #gets the threshold for what the programs must be less than or equal to

    allowed_equipment = [k for k,v in Equipment_Buckets.items() if v <= equipment_threshold]
    allowed_experience = [k for k,v in Experience_Buckets.items() if v <= experience_threshold]
    candidates = db.scalars(select(Program).where(Program.equipment_level.in_(allowed_equipment), Program.difficulty.in_(allowed_experience),Program.number_of_days<=body.days_available)).all()#gets programs that meet the min requirements-- the user is elegible for all of them
    if not candidates: raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail='Program does not exist')
    scored_programs = [
        (score_program(p,equipment_level,body.experience,body.days_available,body.goal),p) for p in candidates
    ]
    scored_programs.sort(key=lambda p: p[0], reverse=True) #sorts the programs in order of best match to worst (highest to lowest score)
    return {
        "programs": [
            {
                "program_id": p.id,
                "name": p.name,
                "description": p.description,
                "difficulty": p.difficulty,
                "number_of_days": p.number_of_days,
                "goal": p.goal,
                "program_length": p.program_length,
                "equipment_level": p.equipment_level,
                'split': p.split,
                "score": round(score),
            }
            for score, p in scored_programs[:3]
        ]
    }
#endpoint to save the chosen program in the database for the user
@app.post('/lifting/{program_id}/choose-program', status_code = status.HTTP_201_CREATED)
def choose_program(program_id:UUID, user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    existing = db.scalar(select(User_Program).where(User_Program.user_id==user_id))
    if existing: db.delete(existing) #cant have more than one program at a time
    program = db.scalar(select(Program).where(Program.id == program_id))
    if not program: raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail='Program not found')
    user_program = User_Program(goal=program.goal,program_id=program_id,user_id=user_id,experience_level=program.difficulty,days_available=program.number_of_days)
    close_stale_workouts(db, user_id) #new program starts fresh so clean up any unfinished workouts from before
    try:
        db.add(user_program)
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail='Could not save program')
    return {'status':'success'}

#endpoint to get the program the user is currently on so the client can show it
@app.get('/lifting/my-program', response_model=My_Program_Out)
def get_my_program(user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    user_program = db.scalar(select(User_Program).where(User_Program.user_id==user_id))
    if user_program is None: raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail='No active programs for the user')
    program = user_program.program
    #logic for giving the estimated time of completion for the upcoming workout based on the median of the past-- if done this workout at least once
    #if a workout is in progress the user is on current_day, otherwise start-workout will bump them to the next day
    has_open_workout = db.scalar(select(exists().where(Workout.user_id==user_id,
                                                       Workout.program_id==user_program.program_id,
                                                       Workout.completed_at.is_(None))))
    target_day = user_program.current_day if has_open_workout else user_program.current_day % program.number_of_days + 1
    past_workout_for_day = db.scalars(select(Workout).where(Workout.user_id==user_id,
                                                           Workout.program_id==user_program.program_id,
                                                           Workout.completed_at.is_not(None),
                                                           Workout.day==target_day)).all()#grabs finished workouts for the same day
    #median instead of mean so a stale workout auto-closed days later doesnt blow up the estimate
    durations = [(w.completed_at-w.started_at).total_seconds()/60 for w in past_workout_for_day]
    median_completion_time = round(median(durations),1) if durations else None #None means they have not done this day yet
    return {
        "program_id": program.id,
        "name": program.name,
        "description": program.description,
        "difficulty": program.difficulty,
        "number_of_days": program.number_of_days,
        "goal": program.goal,
        "program_length": program.program_length,
        "equipment_level": program.equipment_level,
        "split": program.split,
        "current_day": user_program.current_day,
        "next_day": user_program.current_day % program.number_of_days + 1, #same wraparound start-workout uses
        "estimated_completion_time": median_completion_time
    }
#endpoint to return the 3 newest PR's recorded so the lifting dasboard can display them
@app.get('/lifting/newest-records', response_model=Newest_PRs)
def get_newest_records(user_id: UUID = Depends(get_curr_user), db: Session= Depends(get_db)):
    newest_records = {'records':[]} #going to hold the 3 newest PR's if there are 3
    top_3_records = db.execute(select(Exercise.name,Personal_Record.weight, Personal_Record.reps)
                               .join(Exercise,Exercise.id==Personal_Record.exercise_id)
                               .where(Personal_Record.user_id==user_id)
                               .order_by(Personal_Record.achieved_at.desc()).
                               limit(3)).all()
    for pr in top_3_records:
        newest_records['records'].append({'lift_name':pr.name,'weight':pr.weight,'reps':pr.reps})
    return newest_records

@app.get('/lifting/history', response_model=list[Workout_History_Out])
def get_workout_history(user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    workouts = db.execute(
        select(Workout, Program.name)
        .outerjoin(Program, Workout.program_id == Program.id)
        .where(Workout.user_id == user_id, Workout.completed_at.is_not(None))
        .order_by(Workout.completed_at.desc())
        .limit(50)
    ).all()
    result = []
    for workout, name in workouts:
        sets = db.scalars(select(Workout_Set).where(Workout_Set.workout_id == workout.id, Workout_Set.sets == 1)).all()
        result.append({
            'id': workout.id,
            'workout_name': name,
            'day': workout.day,
            'completed_at': workout.completed_at,
            'duration': round((workout.completed_at - workout.started_at).total_seconds() / 60, 1),
            'total_sets': len(sets),
            'total_volume': sum(item.reps * item.weight for item in sets),
            'notes': workout.notes
        })
    return result

@app.post('/body-weight', response_model=Body_Weight_Out, status_code=status.HTTP_201_CREATED)
def log_body_weight(body: Body_Weight_In, user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    entry = Body_Weight(user_id=user_id, weight=body.weight)
    db.add(entry)
    db.commit()
    db.refresh(entry)
    user = db.scalar(select(User).where(User.id == user_id))
    if user is not None:
        user.current_weight = body.weight
        db.commit()
    return entry

@app.get('/body-weight', response_model=list[Body_Weight_Out])
def get_body_weights(user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    return db.scalars(
        select(Body_Weight).where(Body_Weight.user_id == user_id)
        .order_by(Body_Weight.logged_at.desc()).limit(100)
    ).all()

@app.post('/lifting/swap-exercise', status_code=status.HTTP_201_CREATED)
def swap_exercise(body: Swap_Exercise_In, user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    user_program = db.scalar(select(User_Program).where(User_Program.user_id == user_id))
    if user_program is None:
        raise HTTPException(404, 'No active program')
    planned = db.scalar(select(Program_Exercise).where(
        Program_Exercise.program_id == user_program.program_id,
        Program_Exercise.day == body.day,
        Program_Exercise.order == body.order,
    ))
    replacement = db.scalar(select(Exercise).where(Exercise.id == body.exercise_id))
    if planned is None or replacement is None:
        raise HTTPException(404, 'Exercise or program position not found')
    override = db.scalar(select(Program_Exercise_Override).where(
        Program_Exercise_Override.user_program_id == user_program.id,
        Program_Exercise_Override.day == body.day,
        Program_Exercise_Override.order == body.order,
    ))
    if override is None:
        override = Program_Exercise_Override(
            user_program_id=user_program.id, day=body.day, order=body.order,
            exercise_id=body.exercise_id,
        )
        db.add(override)
    else:
        override.exercise_id = body.exercise_id
    db.commit()
    return {'status': 'success'}

#endpoint to get a workout completed in the past week from the lifting dashboard
@app.get('/lifting/get-workout/{workout_id}', response_model=Week_Workout_Out)
def get_workout_from_current_week(workout_id:UUID, user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    summary = {
        'workout_name': None,
        'workout_day': None,
        'total_days': None,
        'duration': None,
        'number_exercises': None,
        'number_sets': None,
        'total_volume': None,
        'best_exercise': None
    } #going to hold the return data for the workout
    #get the workout info first
    workout = db.execute(select(Program.name,Workout.day, Program.number_of_days, Workout.started_at, Workout.completed_at)
                         .outerjoin(Program, Workout.program_id == Program.id)
                         .where(Workout.id==workout_id, Workout.completed_at.is_not(None), Workout.user_id==user_id)).first()
    if workout is None: raise HTTPException(404,'Can not access workout') #either not a workout or not completed
    #now lets get the exercise info-- returns a row per exercise logged during a workout
    exercises = db.execute(select(Exercise.id,Exercise.name,Workout_Set.sets,Workout_Set.weight,Workout_Set.reps)
                           .join(Exercise, Exercise.id == Workout_Set.exercise_id)
                           .where(Workout_Set.workout_id==workout_id,Workout_Set.sets==1)).all()
    summary['workout_name'] = workout.name
    summary['workout_day'] = workout.day
    summary['total_days'] = workout.number_of_days
    summary['duration'] = round((workout.completed_at - workout.started_at).total_seconds() / 60, 1) #minutes, same as the other endpoints
    seen=set() #set to hold the alr seen exercise id's so we only count the other ones since it's by set now
    for e in exercises:
        seen.add(e.id)
    summary['number_exercises'] = len(seen)
    summary['number_sets'] = sum(e.sets for e in exercises)
    summary['total_volume'] = sum(e.weight*e.reps*e.sets for e in exercises)
    if exercises: #max() crashes on an empty list, so only pick a best exercise if something was logged
        best = max(exercises, key=lambda e: e.weight*(1+e.reps/30)) #highest estimated 1RM (Epley)
        summary['best_exercise'] = {'exercise_name': best.name, 'sets': best.sets, 'reps': best.reps, 'weight': best.weight}
    return summary

#endpoint to show the user all of the days of their current program so they can review it
@app.get('/lifting/get-program/days', response_model=Program_Summary_Out)
def get_each_program_day(user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    #first get the program the user is in-- *if they are in one*
    user_program = db.scalar(select(Program)
                             .where(User_Program.user_id == user_id)
                             .join(User_Program, Program.id == User_Program.program_id))
    if user_program is None: raise HTTPException(404, 'User needs to create a program first')
    program_summary = {'goal':user_program.goal,'name':user_program.name,'description':user_program.description,'days':[]} #this is what we will return at the end
    num_days_program = user_program.number_of_days #this is how many days we have in our program
    for i in range(1,num_days_program+1):
        curr_day_exercises = db.execute(select(Exercise.id, Exercise.name, Program_Exercise.order, Program_Exercise.sets, Program_Exercise.reps)
                                        .where(Program_Exercise.program_id==user_program.id, i == Program_Exercise.day)
                                        .join(Exercise, Program_Exercise.exercise_id==Exercise.id)
                                        .order_by(Program_Exercise.order)).all()
        overrides = {
            item.order: item.exercise_id
            for item in db.scalars(select(Program_Exercise_Override).where(
                Program_Exercise_Override.user_program_id == select(User_Program.id).where(User_Program.user_id == user_id).scalar_subquery(),
                Program_Exercise_Override.day == i,
            )).all()
        }
        #each day is an obj that we append to the days key
        program_day={'day':i, 'number_exercises': None, 'number_sets':None, 'exercises':[]} #exercises is an array of objects-- one for each exercise for that day

        num_exercises = len(curr_day_exercises)
        num_sets = 0 #update after each iteration

        for exercise in curr_day_exercises:
            exercise_id = overrides.get(exercise.order, exercise.id)
            exercise_name = db.scalar(select(Exercise.name).where(Exercise.id == exercise_id))
            current_exercise = {'exercise_id': exercise_id, 'order': exercise.order, 'name': exercise_name, 'sets':exercise.sets,'reps':exercise.reps}
            num_sets += exercise.sets #updates for each exercise
            #append to the program_day exercise array
            program_day['exercises'].append(current_exercise)
        program_day['number_exercises'] = num_exercises
        program_day['number_sets'] = num_sets
        program_summary['days'].append(program_day) #now it starts over
    return program_summary

#endpoint to get all of the exercises for the PR section so the user can search over them
@app.get('/lifting/exercises', response_model=Exercise_List_Out)
def get_all_exercises(user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    exercises = db.execute(select(Exercise.id, Exercise.name, Exercise.primary_muscle)
                           .where(Exercise.exercise_category.not_in(['cardio','stretching','plyometrics']))
                           .order_by(Exercise.primary_muscle, Exercise.name)).all()
    if len(exercises) == 0: raise HTTPException(500, 'Could not get any exercises')
    return {'exercises': exercises}

#endpoint to set a PR from the user PR section
@app.post('/lifting/set-pr', status_code=status.HTTP_201_CREATED)
def set_personal_record(body:Personal_Record_In, user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    exercise = db.scalar(select(Exercise).where(Exercise.id == body.exercise_id))
    if exercise is None: raise HTTPException(404, 'Exercise not in the database')
    prior_record = db.scalar(select(Personal_Record).where(Personal_Record.user_id==user_id,Personal_Record.exercise_id==body.exercise_id))
    if prior_record is None: #nothing set for this exercise so just log it
        record = Personal_Record(user_id=user_id, exercise_id=body.exercise_id, weight=body.weight, reps=body.reps)
        try:
            db.add(record)
            db.commit()
            return {'new_pr': True}
        except IntegrityError:
            db.rollback()
            raise HTTPException(500, 'Could not log the record')
    #need to check if the new one has a better one rep max than the old one
    else:
        new_max = body.weight*(1+(body.reps/30))
        curr_max = prior_record.weight*(1+(prior_record.reps/30))
        if new_max > curr_max:#overwrite
            prior_record.weight = body.weight
            prior_record.reps = body.reps
            prior_record.achieved_at = func.now()
            try:
                db.commit()
                return {'new_pr': True}
            except IntegrityError:
                db.rollback()
                raise HTTPException(500, 'Could not update the record')
    return {'new_pr': False}

#endpoint to send the workouts completed from the last 70 days (10 weeks) so we can display the heat map on the welcome screen
#it takes a start date query parameter and gets all workouts past or equal to that day (should be 70 days before the current day)
@app.get('/welcome/lifting', response_model=Send_Workouts_Welcome_Out)
def get_heat_map_workouts(start_date: datetime,user_id: UUID = Depends(get_curr_user), db: Session = Depends(get_db)):
    if start_date.tzinfo is None: raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, detail='Could not process, needs a timezone to filter on')
    workouts = db.scalars(select(Workout)
                          .where(Workout.user_id == user_id, Workout.completed_at.is_not(None), start_date <= Workout.started_at)
                          .order_by(Workout.started_at.desc())).all()
    summary = {'workouts': []} #going to be what we return
    for workout in workouts:
        summary['workouts'].append({'started_at':workout.started_at, 'completed_at': workout.completed_at})
    return summary
