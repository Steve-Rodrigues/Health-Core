# How to Run Health Core

The app has two parts that run at the same time: a **Python (FastAPI) backend** and a **Flutter frontend**, which runs in Chrome. The database is hosted on Supabase, so you don't need to install or set up a database.

## 1. Install the prerequisites (one time)
1. **Python 3.13**: https://www.python.org/downloads/ (on Windows, tick "Add Python to PATH" during install).
2. **Flutter SDK, latest stable version** (it must include Dart 3.13 or newer): https://docs.flutter.dev/get-started/install
3. **Google Chrome.**
4. Check the install by running `flutter doctor` in a terminal. Only the "Chrome" line needs a check mark. Android and iOS warnings don't matter here.

## 2. Unzip the project
5. Unzip the folder somewhere easy to find, for example the Desktop. The steps below call it `capstone/`.

## 3. Start the backend (Terminal #1)
6. Open a terminal and go to the backend folder:
   ```
   cd path/to/capstone/backend
   ```
7. Create a virtual environment and turn it on:
   - **Windows:**
     ```
     python -m venv .venv
     .venv\Scripts\activate
     ```
   - **Mac/Linux:**
     ```
     python3 -m venv .venv
     source .venv/bin/activate
     ```
8. Install the dependencies:
   ```
   pip install -r requirements.txt
   ```
9. Check that the file `backend/.env` exists. It should contain `DATABASE_URL`, `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`.
10. Start the server:
    ```
    uvicorn app.main:app --reload
    ```
11. Check that it works: open http://127.0.0.1:8000 in a browser. You should see `{"msg":"Success"}`. API docs are at http://127.0.0.1:8000/docs.
12. **Leave this terminal open** while you use the app.

## 4. Start the app (Terminal #2)
13. Open a **second** terminal and go to the main project folder (not `backend`):
    ```
    cd path/to/capstone
    ```
14. Download the Flutter packages:
    ```
    flutter pub get
    ```
15. Launch the app in Chrome:
    ```
    flutter run -d chrome
    ```
    The first build takes a minute or two. Chrome then opens with the app.

## 5. Use the app
16. Register a new account on the welcome screen, or sign in with the test account provided. Then complete the short onboarding survey.
17. When you're finished, press `q` in Terminal #2 and `Ctrl + C` in Terminal #1 to stop both parts.

## Troubleshooting
- **The app loads but nothing saves, or you see network errors:** the backend from step 10 isn't running. It must be running at `127.0.0.1:8000`.
- **`uvicorn` or `pip` is "not recognized":** the virtual environment isn't on. Repeat step 7 in that terminal.
- **The backend fails with a "validation error" about settings:** `backend/.env` is missing or isn't inside the `backend` folder.
- **Flutter says the Dart SDK version is too old:** run `flutter upgrade`.
- **The barcode scanner asks for camera access:** allow it in Chrome. You can also type the barcode in by hand.
