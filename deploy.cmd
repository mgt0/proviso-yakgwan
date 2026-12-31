@echo off
rem deploy.cmd : build the public app and send it to Firebase (hosting, auth, firestore rules)
rem needs once : npx -y firebase-tools@16.0.1 login --interactive
setlocal
cd /d "%~dp0app" || exit /b 1
findstr /r /c:"FIREBASE_KEY.*AIza" live.json >nul || (echo FIREBASE_KEY is empty in app\live.json & exit /b 1)
set FLUTTER=flutter
where flutter >nul 2>nul || set FLUTTER=%USERPROFILE%\flutter\bin\flutter.bat
call "%FLUTTER%" build web --output build/live --no-web-resources-cdn --dart-define-from-file=live.json || exit /b 1
cd ..
call npx -y firebase-tools@16.0.1 deploy || exit /b 1
