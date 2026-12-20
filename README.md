# DilSyn Messenger

## 1. Supabase (phone browser se)
1. supabase.com par free project banayein
2. SQL Editor mein `supabase.sql` paste karke Run karein
3. Authentication > Providers > Email > "Confirm email" OFF karein
4. Project Settings > API se URL aur anon key copy karke `src_app/lib/config.dart` mein daalein

## 2. Termux se GitHub par push
    pkg update && pkg install git -y
    git config --global user.name "AapkaNaam"
    git config --global user.email "aap@email.com"
    cd dilsynmessanger
    git init && git branch -M main
    git add . && git commit -m "DilSyn Messenger"
    git remote add origin https://github.com/USERNAME/dilsynmessanger.git
    git push -u origin main
(Password ki jagah GitHub Personal Access Token use karein.)

## 3. APK
GitHub repo > Actions > Build APK > complete hone par Artifacts se `dilsynmessanger-apk` download karein.
