# List services


# Services First Time Setup

## Vikunja

It need a JWT token so you do :
```bash
sudo mkdir -p /var/lib/services/vikunja

# Generate a random secret and save it to a .env file
echo "VIKUNJA_SERVICE_JWTSECRET=$(openssl rand -base64 32)" | sudo tee /var/lib/services/vikunja/secret.env
```
Now you need to write the folllowing in the vikunja secret : 

```vim
# Enable OIDC
VIKUNJA_AUTH_OPENID_ENABLED=true

# Provider Settings (The 'authentik' part in the key is your provider ID)
VIKUNJA_AUTH_OPENID_PROVIDERS_authentik_NAME=Authentik
VIKUNJA_AUTH_OPENID_PROVIDERS_authentik_AUTHURL=https://authentik.yourdomain.com/application/o/vikunja/
VIKUNJA_AUTH_OPENID_PROVIDERS_authentik_CLIENTID=your_client_id_from_authentik
VIKUNJA_AUTH_OPENID_PROVIDERS_authentik_CLIENTSECRET=your_client_secret_from_authentik

# Scopes required
VIKUNJA_AUTH_OPENID_PROVIDERS_authentik_SCOPE=openid profile email
```

For the Authentik OIDC, you also need to create the Authentik Application and Provider (OAUT2/OIDC) (implicit consent) (confidential) (https://vikunja.yourdomain.com/auth/openid/authentik). 
Then, cloudflare now blocks the Vikunja requests to Authentik (because vikunja exit our server and go back inside by Cloudflare). We thus need to create a bypass :
1. Got to cloudflare Zero Trust Dashboard
2. Policies -> Create new Policy
3. Policy Name = Internal Server Bypass  |  Action = Bypass  |  Include = IP Range 
4. Fill that field with your local IP using `curl -6 ifconfig.me` and `curl -4 ifconfig.me` (Use CIDR notation : IPV6/128 | IPV4/32)
5. Now Save, Select the *.yourdomain.com and set that policy at the top
6. Now, requests from the set IP (ourself) can pass through cloudflare ! 



## LLDAP

Used as a backend for Authelia

1. Pre-build setup
```bash    
sudo mkdir -p /var/lib/services/lldap/secrets
tr -cd 'a-z0-9A-Z' < /dev/urandom | head -c 32 | sudo tee /var/lib/services/lldap/secrets/admin_password
tr -cd 'a-z0-9A-Z' < /dev/urandom | head -c 64 | sudo tee /var/lib/services/lldap/secrets/jwt_secret
```

2. Post-build setup
```bash
# Change recursively the owner of these fodlder to the lldapp user can use them
sudo chown -R lldap:lldap /var/lib/lldap/

sudo chmod 700 /var/lib/services/lldap/secrets 
sudo chmod 600 /var/lib/services/lldap/secrets/admin_password
sudo chmod 600 /var/lib/services/lldap/secrets/jwt_secret

# If needed
sudo systemctl restart lldap
```

## Authentik
Require : LLDPA

1. Pre-build setup
```bash
sudo mkdir -p /var/lib/services/authentik

# Create a fresh file or overwrite the broken one
# Generate a new random password and key
PW=$(openssl rand -base64 24)
KEY=$(openssl rand -base64 36)

# Write them to the file using both variable names
# AUTHENTIK_SECRET_KEY: Used to encrypt browser cookies and tokens
# AUTHENTIK_POSTGRESQL__PASSWORD: The password the server uses to talk to the database.
# POSTGRES_PASSWORD: The password the database sets for itself on startup. 
sudo bash -c "cat <<EOF > /var/lib/services/authentik/secrets.env
AUTHENTIK_SECRET_KEY=$KEY
AUTHENTIK_POSTGRESQL__PASSWORD=$PW
POSTGRES_PASSWORD=$PW
EOF"

# Secure the file initially
sudo chmod 600 /var/lib/services/authentik/secrets.env
```

2. Post-build setup
```bash
# Permission changes (The 'authentik' user exists only after rebuild)
sudo chown authentik:authentik /var/lib/services/authentik/secrets.env
sudo chown -R 1000:1000 /var/lib/services/authentik/media
sudo chown -R 1000:1000 /var/lib/services/authentik/certs
sudo chown -R 1000:1000 /var/lib/services/authentik/custom-templates

# NOW restart services so it reads the password file
sudo systemctl restart docker-authentik-server
sudo systemctl restart docker-authentik-worker
```

1. Troubleshooting
```bash
# Test Authentik if error 502
curl -I http://127.0.0.1:9000/
# Examine logs
docker logs authentik-server --tail 50
# restart services
systemctl restart docker-authentik-server
systemctl restart docker-authentik-worker

# Then put the bootstrap admin password manually with:
# sudo vim /var/lib/services/authentik/secrets.env
# AUTHENTIK_BOOTSTRAP_PASSWORD=YourStrongPasswordHere
# AUTHENTIK_BOOTSTRAP_EMAIL=YourEmail
```

Then, after cloudflare work and you have access to the website, you will need to 
1. Log in as admin (login: akadmin | password: the one set as AUTHENTIK_BOOTSTRAP_PASSWORD). 
2. Go to `Settings` and `Change password`
3. Remove the `BOOTSTRAP` env variables in `/var/lib/services/authentik/secrets.env`

For the step `1. login`, if you have "Invalid password":
1. Find the `.py` script : `sudo docker exec -it authentik-server find / -name manage.py 2>/dev/null`
2. Execute is to get a token to lon in as root : `sudo docker exec -it authentik-server python3 /manage.py create_recovery_key 1 akadmin`
3. You will receive something like `/recovery/use-token/<TOKEN>/`. Use it to go to : `https://authentik.<YOUR-DOMAIN>/recovery/use-token/<TOKEN>/`
4. You are now logged as akadmin, go to the previous point `2`

For using the option `Connect with Google account` :
1. Go to https://console.cloud.google.com
2. Search `New project`. Name it `Homelab-SSO`
3. Now search `OAuth Consent Screen`
4. Target = External | email = Your email
5. Go to the left menu : `Credential` -> `Create a credential`
6. Application Type = Web app | name = Authentik Server | Authorized redirect URIs = `https://authentik.<YOUR-DOMAIN>/source/oauth/callback/google/`
7. Create. Copy the `Client ID` and the `Cllient Secret` and copy them into authentik app (Authentik -> Directory (left menu) -> Federation & Social Login -> Create Google OAuth Source)

Set up Authentik login page
1. Got to Step -> Search `default-authentication-identification` and edit it
2. Password step = default-authentication-password --> Let users sign up
3. Source available = google (the one your just created before)

Now we want other apps to use Authentik when a user arrive in them.
1. Go to Authentik as `akadmin`
2. Application -> Provider -> Create Provider -> Proxy provider
3. Name = Homepage-provider (example service) |  Authorization flux = default-provider-authorization-implicit-consent | External host = https://homepage.<YOUR-DOMAIN> | Internal host = http://127.0.0.1:3000 (the internal service ip:port)
4. Application -> Application -> Create applicaiton 
5. Name = Homepage | slug = homepage | Provider = Homepage-provider | UI Setting -> Launch URL = https://homepage.<YOUR-DOMAIN>
6. Now go in the newly created application -> Policy -> Create binding -> add group -> Select the group that have access to that website (when someone go into your homepage service, they will ask to authentik about its group identity, if not included into they will not be authorized)

Now we want authentik to actually accept redirect from the other websites
1. Applications -> Outposts
2. Modify the default "authentik Embedded Outpost" : Add the applications you want
3. Save

For Vikunja :
1. Got to Outpost
2. Follow : https://integrations.goauthentik.io/chat-communication-collaboration/vikunja/
3. Don't forget to set up the Client ID and client secret in the Vikunja section above

## Cloudflared

```bash
(nix shell nixpkgs#cloudflared)
cloudflared tunnel login
cloudflared tunnel create homelab-tunnel
# This created a tunnel secret and printed a UUID (use it in the following commands)

sudo mkdir -p /var/lib/cloudflared
sudo cp ~/.cloudflared/<YOUR-UUID>.json /var/lib/cloudflared/cert.json
sudo chmod 600 /var/lib/cloudflared/cert.json

# After the rebuild, when cloudflared wil turn on :
sudo chown cloudflared:cloudflared /var/lib/cloudflared/cert.json
```

Then update the UUID in the `cloudflared.nix` file.

Then we need to set up the Cloudflare CNAME (that link the DNS address to the tunnel we created)

1. Go to the Cloudflare dashboard -> DNS -> Records
2. Create a Record for the root domain : Type=CNAME | name=<YOUR-DOMAIN-ROOT> | target=<TUNNEL-UUID>.cfargotunnel.com | Proxied=true
3. Create a Record for all the subdomain : Type=CNAME | name=* (actually idk if it is only '*' or '*'.<YOUR-DOMAIN-ROOT>) | target=<TUNNEL-UUID>.cfargotunnel.com | Proxied=true

Before opening the server to all the internet, we need to verify that it work well. However for that we still need a working DNS record. So we create one but that only us can use with a one time PIN

1. Go to cloudflare zero trust dashboard
2. 'Access control' -> 'Application' -> 'Add an application' -> 'Self Hosted'
3. Application name="Homelab"
4. Public Hostname=*.<YOUR-DNS-DOMAIN>
5. Accept all available identity providers = false
6. Check 'One-time PIN'
7. Create a policy. Action = "Allow" | Include : "Emails" = YOUR-MAIL
8. Create that app. After that only your email can receive a one time pin code to access your server (it is secured!)
9. Do the same for the root domain : Application name="Homelab" | Public Hostname=<YOUR-DNS-DOMAIN>

## Forgejo

Nothing particular to configure, it may just fail when rebuild nixos sometimes but is actually running (rebuild if needed, it shuold work)

To Mirror your Github account : 

Create the small script :
```bash
vim ~/forgejo_github_migration.sh
```

Copy the script (and modify the parameters) :
```bash
#!/usr/bin/env bash

# --- CONFIGURATION ---
GITHUB_USER="YOUR-GITHUB-USER"
# Your GitHub Personal Access Token (Needs 'repo' scope)
GITHUB_TOKEN="ghp_your_github_token_here"

FORGEJO_URL="http://127.0.0.1:FORGEJO-PORT"     # use local port to ease the process (no auth error)
FORGEJO_TOKEN="your_forgejo_token_here"
# ---------------------

echo "Fetching repositories from GitHub..."

# Ask GitHub for all your repositories (up to 100)
REPOS_JSON=$(curl -s -H "Authorization: token $GITHUB_TOKEN" \
  "https://api.github.com/user/repos?type=owner&per_page=100")

# Extract names using jq
REPOS=$(echo $REPOS_JSON | jq -r '.[].name')

count=0

for REPO in $REPOS; do
  echo -n "Processing $REPO... "

  # Check if private on GitHub (to set private on Forgejo)
  IS_PRIVATE=$(echo $REPOS_JSON | jq -r ".[] | select(.name==\"$REPO\") | .private")

  HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}\n" -X POST "$FORGEJO_URL/api/v1/repos/migrate" \
    -H "accept: application/json" \
    -H "Authorization: token $FORGEJO_TOKEN" \
    -H "Content-Type: application/json" \
    -d "{
      \"auth_token\": \"$GITHUB_TOKEN\",
      \"clone_addr\": \"https://github.com/$GITHUB_USER/$REPO.git\",
      \"mirror\": true,
      \"repo_name\": \"$REPO\",
      \"service\": \"github\",
      \"private\": $IS_PRIVATE,
      \"wiki\": true,
      \"labels\": true,
      \"issues\": true,
      \"pull_requests\": true,
      \"releases\": true
    }")

  if [ "$HTTP_CODE" == "201" ]; then
    echo "✅ MIGRATED"
  elif [ "$HTTP_CODE" == "409" ]; then
    echo "⏭️  SKIPPED (Already exists)"
  else
    echo "❌ ERROR (Status: $HTTP_CODE)"
  fi
    
  # Sleep to not overload the server
  sleep 2
done

echo "Migration commands sent! Check your Forgejo dashboard."
```

Now run the script : 
```bash
chmod +x ~/forgejo_github_migration.sh
nix-shell -p curl jq --run ~/forgejo_github_migration.sh
```

IMPORTANT : For private repo, the previous script is a bit broken. It create them but the sync are then not done.
To solve that:
1. Go in the private repo your want to sync in forgejo
2. Verify the URL is OK (https://github.com/<USER>/<REPO-NAME>.git)
3. Just below, replace the existing `Username` by <USER>, and set `Password` as the Personal access token from github
4. Save and then verify it works


## Immich

1. Pre-build Setup (Create Secrets)
```bash
PW=$(openssl rand -base64 24)
sudo mkdir -p /var/lib/services/immich/secrets
sudo bash -c "cat <<EOF > /var/lib/services/immich/secrets/secrets.env
DB_PASSWORD=$(openssl rand -base64 24)
POSTGRES_PASSWORD=\$PW
EOF"
sudo chmod 600 /var/lib/services/immich/secrets/secrets.env
```

fix db issues :
```bash
# Ensure photos go to the 4TB Drive!
sudo mkdir -p /mnt/storage-4tb/services/immich
sudo chown -R 1000:1000 /mnt/storage-4tb/services/immich
sudo chmod -R 777 /mnt/storage-4tb/services/immich

# Fix DB extensions
sudo -u postgres psql -d immich -c "UPDATE pg_extension SET extowner = (SELECT oid FROM pg_roles WHERE rolname = 'immich') WHERE extname = 'vectors';"
```

Add OIDC inside the app.


## ROMM

Create the authentik OAuth provider (https://docs.romm.app/4.5.0/OIDC-Guides/OIDC-Setup-With-Authentik/) 

Create a twitch IGDB API key :
1. Go to the Twitch Developer Portal (https://dev.twitch.tv/)
2. Register an application 
    - name : romm.<YOUR-DOMAIN>
    - redirection url (not used) : https://localhost 
    - category : application integration 
3. After creating it, click to access it, create a secret and get the client ID and Client Secret => to put in the folowing secret file

```bash
# Create the directory
sudo mkdir -p /var/lib/services/romm/secrets
sudo mkdir -p /var/lib/services/romm/config
# Generate passwords
DB_PASS=$(openssl rand -base64 24)
AUTH_SECRET=$(openssl rand -base64 32)

# Write to the environment file. We include both variable names so the same file works for App and DB
sudo bash -c "cat <<EOF > /var/lib/services/romm/secrets/secrets.env
DB_PASSWD=$DB_PASS
MARIADB_PASSWORD=$DB_PASS
MARIADB_ROOT_PASSWORD=$(openssl rand -base64 24)
ROMM_AUTH_SECRET_KEY=$AUTH_SECRET
EOF"

sudo vim /var/lib/services/romm/secrets.env
# Add the OIDC Client ID and Secret 
# OIDC_CLIENT_ID=your_authentik_client_id_here
# OIDC_CLIENT_SECRET=your_authentik_client_secret_here
# Add the IGDB keys:
# IGDB_CLIENT_ID=...
# IGDB_CLIENT_SECRET=...

# Secure the file
sudo chmod 600 /var/lib/services/romm/secrets/secrets.env

# Add an empty config file : 
sudo touch /var/lib/services/romm/config/config.yml
```


To download the roms (2h30)
```bash
cd /mnt/storage-4tb/services/romm/library
nix-shell -p internetarchive
ia configure
# Enter your Internet Archive email and password

ia download tiny-best-set-go tiny-best-set-go-games.zip

# After the download 
sudo unzip tiny-best-set-go-games.zip -d ./temp_set
ls -R ./temp_set

# Se placer au bon endroit
cd /mnt/storage/services/romm/library

sudo mkdir -p roms/mame
sudo mkdir -p roms/gb
sudo mkdir -p roms/gba
sudo mkdir -p roms/gbc
sudo mkdir -p roms/gg
sudo mkdir -p roms/sms
sudo mkdir -p roms/nes
sudo mkdir -p roms/snes
sudo mkdir -p roms/megadrive
sudo mkdir -p roms/pcengine
sudo mkdir -p roms/neogeo/bios

# Déplacer les dossiers simples
sudo cp tiny-best-set-go/temp_set/Roms/GB/* roms/gb/
sudo cp tiny-best-set-go/temp_set/Roms/GBA/* roms/gba/
sudo cp tiny-best-set-go/temp_set/Roms/GBC/* roms/gbc/
sudo cp tiny-best-set-go/temp_set/Roms/GG/* roms/gg/ 
sudo cp tiny-best-set-go/temp_set/Roms/MS/* roms/sms/
sudo cp tiny-best-set-go/temp_set/Roms/NEOGEO/* roms/neogeo/

# Déplacer les dossiers avec renommage
sudo cp tiny-best-set-go/temp_set/Roms/FC/* roms/nes/
sudo cp tiny-best-set-go/temp_set/Roms/SFC/* roms/snes/
sudo cp tiny-best-set-go/temp_set/Roms/MD/* roms/megadrive/
sudo cp tiny-best-set-go/temp_set/Roms/PCE/* roms/pcengine/
sudo cp tiny-best-set-go/temp_set/Roms/ARCADE/* roms/mame/

sudo cp tiny-best-set-go/temp_set/BIOS/neogeo.zip roms/neogeo/bios/

# GameBoy / GBA
sudo mkdir -p roms/gb/bios roms/gba/bios roms/gbc/bios
sudo cp tiny-best-set-go/temp_set/BIOS/gb_bios.bin roms/gb/bios/
sudo cp tiny-best-set-go/temp_set/BIOS/gba_bios.bin roms/gba/bios/
sudo cp tiny-best-set-go/temp_set/BIOS/gbc_bios.bin roms/gbc/bios/

# NES (Disksys pour les jeux Famicom Disk System)
sudo mkdir -p roms/nes/bios
sudo cp tiny-best-set-go/temp_set/BIOS/disksys.rom roms/nes/bios/


# Cleanup
sudo rm tiny-best-set-go-games.zip
sudo rm -rf ./temp_extract
```

For N64 :
```bash
cd /mnt/storage/services/romm/library/roms/n64/
sudo wget -r -np -nd -l1 -A "*(USA).zip" -R "*(Beta)*,*(Proto)*,*(LodgeNet)*,*(Demo)*,*(Test)*" https://myrient.erista.me/files/No-Intro/Nintendo%20-%20Nintendo%2064%20%28BigEndian%29/
```


many downloads : 
```bash
vim /mnt/storage/services/romm/library/myrient_download.sh
```
```bash
#!/usr/bin/env bash

# Base Library Path
BASE_PATH="/mnt/storage-4tb/services/romm/library/roms"

# Define the platforms and their Myrient URLs
declare -A platforms
platforms[nes]="https://myrient.erista.me/files/No-Intro/Nintendo%20-%20Nintendo%20Entertainment%20System%20(Headered)/"
platforms[snes]="https://myrient.erista.me/files/No-Intro/Nintendo%20-%20Super%20Nintendo%20Entertainment%20System/"
platforms[gbc]="https://myrient.erista.me/files/No-Intro/Nintendo%20-%20Game%20Boy%20Color/"
platforms[nds]="https://myrient.erista.me/files/No-Intro/Nintendo%20-%20Nintendo%20DS%20(Decrypted)/"
platforms[n64]="https://myrient.erista.me/files/No-Intro/Nintendo%20-%20Nintendo%2064%20(BigEndian)/"
platforms[sms]="https://myrient.erista.me/files/No-Intro/Sega%20-%20Master%20System%20-%20Mark%20III/"
platforms[amiga]="https://myrient.erista.me/files/No-Intro/Commodore%20-%20Amiga/"
platforms[zxs]="https://myrient.erista.me/files/No-Intro/Sinclair%20-%20ZX%20Spectrum%20%2B3/"
platforms[c64]="https://myrient.erista.me/files/No-Intro/Commodore%20-%20Commodore%2064/"

# Standard Filters
INCLUDE="*(USA).zip"
EXCLUDE="*(Beta)*,*(Proto)*,*(LodgeNet)*,*(Demo)*,*(Test)*,*(Aftermarket)*,*(Video)*,*(Private)*"

echo "Starting massive download to $BASE_PATH..."

for console in "${!platforms[@]}"; do
    TARGET_DIR="$BASE_PATH/$console"
    URL="${platforms[$console]}"
    
    echo "-----------------------------------------------------------"
    echo "PROCESSING: $console"
    echo "TARGET: $TARGET_DIR"
    echo "-----------------------------------------------------------"
    
    # Create folder
    sudo mkdir -p "$TARGET_DIR"
    cd "$TARGET_DIR" || exit
    
    # Download
    sudo wget -r -np -nd -l1 -nc \
        -A "$INCLUDE" \
        -R "$EXCLUDE" \
        "$URL"
done

echo "All downloads finished! Don't forget to 'Scan' in RomM."
```

launch the detached script
```bash
bash /mnt/storage/services/romm/library/myrient_download.sh &
```


## Filebrowser quantum

```bash
# Create the directories
sudo mkdir -p /mnt/storage-4tb/services/filebrowser-quantum/files
sudo mkdir -p /mnt/storage/services/filebrowser-quantum/files

# Create the initial config.yaml mapping /srv as the primary file location
sudo bash -c 'cat <<EOF > /var/lib/services/filebrowser-quantum/data/config.yaml
server:
  port: 80
  database: "/home/filebrowser/data/database.db"
  cacheDir: "/home/filebrowser/data/tmp"
  sources:
    - path: /srv
      config:
        defaultEnabled: true
EOF'

# Securely set up the initial admin password
sudo bash -c 'cat <<EOF > /var/lib/services/filebrowser-quantum/secrets.env
FILEBROWSER_ADMIN_PASSWORD=$(openssl rand -base64 24)
EOF'

sudo chmod 600 /var/lib/services/filebrowser-quantum/secrets.env
```

Add OIDC config :
```bash
sudo vim /var/lib/services/filebrowser-quantum/secrets.env
# FILEBROWSER_OIDC_CLIENT_ID=your_authentik_client_id_here
# FILEBROWSER_OIDC_CLIENT_SECRET=your_authentik_client_secret_here
```

If using onlyoffice, add the common secret : 

```bash
sudo vim /var/lib/services/filebrowser-quantum/secrets.env
# FILEBROWSER_ONLYOFFICE_SECRET=the_onlyoffice_secret
```

Don't forget to set permissions to auto-creates user, even auto created admin users won't have permissions to create/delete/modify file/folders


## Onlyoffice

used un pair with filebrowser quantum : 

```bash
sudo vim /var/lib/services/onlyoffice/secrets.env
# JWT_SECRET=the_onlyoffice_secret
sudo chmod 600 /var/lib/services/onlyoffice/secrets.env
```


## Quartz

First, replace the variables in the `quartz.nix` to the right ones in the script.

Because your repository is private in Forgejo, the build script needs permission to clone it locally.
1. Go to your Forgejo UI -> Settings -> Applications.
2. Generate a new Token named quartz-builder (Grant it "Read" access to repositories).
3. Then add the forgejo key :
```bash
sudo mkdir -p /var/lib/services/quartz

# Create the secret file
sudo bash -c "cat <<EOF > /var/lib/services/quartz/secrets.env
FORGEJO_TOKEN=your_forgejo_token_here
EOF"

# Secure the file so only root (who runs the systemd service) can read it
sudo chmod 600 /var/lib/services/quartz/secrets.env
```

Then create a forgejo webhook : 
1. Go to the repo settings
2. "Add Webhook"
3. target url = http://127.0.0.1:9001/hooks/rebuild-quartz  |  HTTP = POST  | Trigger on = Push Events
4. Save
5. Optional : Test the webhook (small button at the bottom of the page) while looking at : `journalctl -fu build-quartz.service`


## Borgmatic (Backups)

Backs up the fast SSD (`/var/lib/services`) and the bulk HDD (`/mnt/storage-4tb`) to the backup drive (`/mnt/storage`). It automatically safely dumps Postgres/MariaDB databases before backing up.

Pre-build setup (Generate Repository Passphrase)
```bash
sudo mkdir -p /var/lib/borgmatic
echo "$(openssl rand -base64 32)" | sudo tee /var/lib/borgmatic/passphrase
sudo chmod 600 /var/lib/services/passphrase
```
After a rebuild, execute the command :
```bash
sudo borgmatic init -e repokey-blake2
# Set up the borgmatic pass
```

Monitoring commands
```bash
# See logs for last days
sudo journalctl -u borgmatic.service --since yesterday

# See current lgos
sudo journalctl -fu borgmatic.service

# Manually start the service once (nice for testing + the first backup surveillance)
sudo systemctl start borgmatic.service

# Bormatic info
sudo borgmatic info

sudo borgmatic list

```

## Wanderer

```bash
sudo mkdir -p /var/lib/services/wanderer

ENCRYPTION_KEY=$(openssl rand -hex 16)
MEILI_KEY=$(openssl rand -hex 24)

sudo bash -c "cat > /var/lib/services/wanderer/.env <<EOF
POCKETBASE_ENCRYPTION_KEY=$ENCRYPTION_KEY
MEILI_MASTER_KEY=$MEILI_KEY
EOF"

sudo chmod 600 /var/lib/services/wanderer/.env
```

After that you will need to create an admin user. Either :
- follow the url in the wanderer db log
- use the command : `docker exec -it <wanderer-db-container-name> /pocketbase superuser upsert your_email@example.com your_secure_password`

Then go to the pocketbase (wanderer-db) page, left menu: database | table: users | "edit collection" | "Options" | "Oauth2" : Enable+"Add Provider" | "OpenID Connect" | Enter the OIDC Provider 

FOR BULK UPLOAD  :
```bash
# sudo cp /mnt/storage-4tb/services/filebrowser-quantum/files/arthur-delannoy/030-Projets_Et_Loisirs/randonnée/a_faire/randoxygene/* /var/lib/services/wanderer/uploads/
sudo cp FILEPATH_GPX /var/lib/services/wanderer/uploads/

docker exec -it wanderer-web run-parts /etc/periodic/15min
```


## Scanopy

```bash
sudo mkdir -p /var/lib/services/scanopy

DB_PW=$(openssl rand -hex 24)

sudo bash -c "cat <<EOF > /var/lib/services/scanopy/secrets.env
POSTGRES_PASSWORD=$DB_PW
SCANOPY_DATABASE_URL=postgresql://postgres:$DB_PW@scanopy-db:5432/scanopy
EOF"

sudo chmod 600 /var/lib/services/scanopy/secrets.env
```


## Komga

```bash
sudo vim /var/lib/services/komga/secrets.env
```

```env 
# /var/lib/services/komga/secrets.env

# Tell Komga to use Authentik
SPRING_SECURITY_OAUTH2_CLIENT_REGISTRATION_AUTHENTIK_CLIENT_ID=komga
SPRING_SECURITY_OAUTH2_CLIENT_REGISTRATION_AUTHENTIK_CLIENT_SECRET=your_authentik_client_secret_here
SPRING_SECURITY_OAUTH2_CLIENT_REGISTRATION_AUTHENTIK_SCOPE=openid,profile,email
SPRING_SECURITY_OAUTH2_CLIENT_REGISTRATION_AUTHENTIK_AUTHORIZATION_GRANT_TYPE=authorization_code
SPRING_SECURITY_OAUTH2_CLIENT_REGISTRATION_AUTHENTIK_CLIENT_NAME=Authentik

# The URL to your Authentik Application (MUST end in a trailing slash)
SPRING_SECURITY_OAUTH2_CLIENT_PROVIDER_AUTHENTIK_ISSUER_URI=https://authentik.arthur-lab.com/application/o/komga/

# Allow Komga to automatically create a user on their first Authentik login
KOMGA_OAUTH2ACCOUNTCREATION=true
```

```bash
sudo chmod 600 /var/lib/services/komga/secrets.env
```



## Sonarr & Prowlarr & Radarr 

```bash
sudo docker stop prowlarr
sudo nano /var/lib/services/prowlarr/config.xml
# Change to: <AuthenticationMethod>External</AuthenticationMethod>
sudo docker restart prowlarr
```


## Recyclaar

We need to inject Sonarr and Radarr API key in the config file

```bash
sudo vim /var/lib/services/recyclarr/secrets.env

# Add these lines with the right keys :
# SONARR_API_KEY=xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
# RADARR_API_KEY=yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy
```

Check its working with :

```bash
docker exec -it recyclarr recyclarr sync
```


## Diun

Create a STMP password (here on gmail) : https://myaccount.google.com/apppasswords

```bash
vim /var/lib/services/diun/secrets.env
```

```bash
DIUN_NOTIF_MAIL_USERNAME=your.homelab@gmail.com
DIUN_NOTIF_MAIL_PASSWORD=PQSSWORD
```



## FreshRSS


```bash
sudo mkdir /var/lib/services/freshrss
sudo vim /var/lib/services/freshrss/secrets.env

# Then set :
# OIDC_ENABLED=1
# OIDC_CLIENT_ID=ID
# OIDC_CLIENT_SECRET=SECRET
# OIDC_PROVIDER_METADATA_URL=https://authentik.arthur-lab.com/application/o/freshrss/.well-known/openid-configuration

# OIDC_X_FORWARDED_HEADERS=X-Forwarded-Host X-Forwarded-Port X-Forwarded-Proto
# OIDC_CLIENT_CRYPTO_KEY=RANDOM-STRING
# OIDC_REMOTE_USER_CLAIM=preferred_username
# OIDC_SCOPES=openid profile email
```


## AriaNG

```bash
sudo mkdir -p /var/lib/services/ariang
sudo vim /var/lib/services/ariang/secrets.env

# RPC_SECRET=your_super_secret_password_here
```


## Obsidian2docmost

```bash
mkdir ~/projects
cd ~/projects
git clone https://github.com/ArthurDelannoyazerty/obsidian2docmost.git
cd obsidian2docmost
sudo docker build -t obsidian2docmost:latest .
```


## Homepage

```bash
sudo vim /var/lib/homepage/secrets.env
```

```bash
HOMEPAGE_OIDC_CLIENT_SECRET="<your-authentik-client-secret-here>"
HOMEPAGE_AUTH_SECRET="PutARandomLongStringHereThatNobodyKnows!"
```


## Navidrome importer

```bash
sudo mkdir -p /var/lib/services/navidrome-importer
sudo nano /var/lib/services/navidrome-importer/env
# contents:
# ACOUSTID_API_KEY=...
# YT_API_KEY=...
# SPOTIFY_CLIENT_ID=
# SPOTIFY_CLIENT_SECRET=
# DOWNLOAD_SLEEP_MIN=2
# DOWNLOAD_SLEEP_MAX=6
sudo chmod 600 /var/lib/services/navidrome-importer/env
```



# LiteLLM

`/var/lib/services/litellm/postgres.env`

```bash
POSTGRES_USER=litellm
POSTGRES_PASSWORD=<long-random-url-safe-password>
POSTGRES_DB=litellm
```

`/var/lib/services/litellm/litellm.env`

```bash
DATABASE_URL=postgresql://litellm:<same-password>@litellm-db:5432/litellm

LITELLM_MASTER_KEY=sk-<random-secret>
LITELLM_SALT_KEY=sk-<random-secret>

GENERIC_CLIENT_ID=<authentik-client-id>
GENERIC_CLIENT_SECRET=<authentik-client-secret>
```


## What up docker (wud)

sudo mkdir -p /var/lib/services/whats-up-docker
sudo nano /var/lib/services/whats-up-docker/secrets.env

WUD_AUTH_ADMIN_USER=admin
WUD_AUTH_ADMIN_PASSWORD=YourSecurePasswordHere

sudo chmod 600 /var/lib/services/whats-up-docker/secrets.env

## Gatus

```bash
sudo mkdir -p /var/lib/services/gatus
sudo chmod 700 /var/lib/services/gatus
echo "GATUS_BORGMATIC_TOKEN=$(openssl rand -hex 32)" | sudo tee /var/lib/services/gatus/secrets.env > /dev/null
sudo chmod 600 /var/lib/services/gatus/secrets.env
```
# SOPS Setup

## Keys explained

- **Admin Public Key** (`age1...` in `.sops.yaml`)
    - Used every time you save `secrets.yaml` to lock a spare copy of the secrets so your Bitwarden backup can unlock them later.
    - Safe to commit in the public Git repo.
- **Admin Private Key** (`AGE-SECRET-KEY-1...` in Bitwarden)
    - Only used in an emergency if `nixos-homelab`'s SSD dies (since the SSD holds `/etc/ssh/ssh_host_ed25519_key`, which is not in Git or Borgmatic) or when adding a second server later.
    - Never commit to Git.
- **Server Public Key** (`age1...` from `ssh-to-age` in `.sops.yaml`)
    - Used every time you save `secrets.yaml` to lock a copy of the secrets specifically for `nixos-homelab`.
    - Safe to commit in the public Git repo.
- **Server Private Key** (`/etc/ssh/ssh_host_ed25519_key` on `nixos-homelab`)
    - The server's private SSH host key, generated automatically when `sshd` first starts after enabling OpenSSH.
    - Unlike user SSH keys (`~/.ssh/id_ed25519`) that prove who you are to a server, a host key proves what the server is to connecting clients.
    - Used automatically on every boot / `nh os switch` by `sops-nix` to decrypt secrets into RAM (`/run/secrets/`), and used via `sudo` whenever you edit `secrets.yaml` directly on the homelab.

---

## Initial setup

### 1 - Generate admin keypair
Run this once (on your PC or temporarily on `nixos-homelab`):

```bash
mkdir -p ~/.config/sops/age
chmod 700 ~/.config/sops/age
nix shell nixpkgs#age -c age-keygen -o ~/.config/sops/age/keys.txt
chmod 600 ~/.config/sops/age/keys.txt
cat ~/.config/sops/age/keys.txt
```

1. Copy the `AGE-SECRET-KEY-1...` line into **Bitwarden** (Secure Note) right now
2. Copy the `# public key: age1...` line (this is your **admin public key**) 
3. Once verified (after Step 4), you can safely delete `~/.config/sops/age/keys.txt` from disk if you only edit on `nixos-homelab`. **Never delete it from Bitwarden.** 

### 2 - Get the server public key
On **`nixos-homelab`**, confirm the SSH host key exists and convert its public key to `age`:

```bash
ls -la /etc/ssh/ssh_host_ed25519_key.pub
cat /etc/ssh/ssh_host_ed25519_key.pub | nix run nixpkgs#ssh-to-age
```

The output `age1...` is your **homelab public key** 

### 3 - Configure `.sops.yaml`
Create `.sops.yaml` at the repo root (`~/nixos-config/.sops.yaml`):

```yaml
keys:
  - &admin age1YOUR_ADMIN_PUBLIC_KEY_HERE
  - &homelab age1YOUR_HOMELAB_PUBLIC_KEY_HERE

creation_rules:
  - path_regex: hosts/homelab/secrets\.ya?ml$
    key_groups:
      - age:
          - *admin
          - *homelab
```

### 4 - Create the encrypted `hosts/homelab/secrets.yaml`
On **`nixos-homelab`** (from `~/nixos-config`), run `sops` as your normal user while feeding it the server's private key via `sudo` (this keeps `secrets.yaml` owned by `arthur`, not `root`, and requires no `keys.txt` on the server):

```bash
SOPS_AGE_KEY="$(sudo nix run nixpkgs#ssh-to-age -- -private-key -i /etc/ssh/ssh_host_ed25519_key)" nix run nixpkgs#sops -- hosts/homelab/secrets.yaml
```

Replace the template content with your actual keys (quote values containing `=`, `/`, or `+`, and watch for accidental spaces), save, and quit:

```yaml
grafana:
  secret_key: "<new_random_hex>"
homepage:
  immich_key: "<new_immich_key>"
  authentik_key: "<new_authentik_token>"
  sonarr_key: "<HOMEPAGE_VAR_SONARR_KEY>"
  jellyfin_key: "<HOMEPAGE_VAR_JELLYFIN_KEY>"
  seerr_key: "<HOMEPAGE_VAR_SEERR_KEY>"
  romm_key: "<HOMEPAGE_VAR_ROMM_KEY>"
  komga_username: "<HOMEPAGE_VAR_KOMGA_USERNAME>"
  komga_password: "<HOMEPAGE_VAR_KOMGA_PASSWORD>"
  komga_key: "<HOMEPAGE_VAR_KOMGA_KEY>"
  oidc_client_secret: "<HOMEPAGE_OIDC_CLIENT_SECRET>"
  auth_secret: "<HOMEPAGE_AUTH_SECRET>"
```

SOPS encrypts all values in place when you save and exit.

### 5 - Verify before switching
```bash
# Confirm values are encrypted (only ciphertext + sops metadata visible)
cat hosts/homelab/secrets.yaml

# Confirm BOTH recipients (*admin and *homelab) are listed so Bitwarden recovery works
grep 'recipient:' hosts/homelab/secrets.yaml

# Stage files (Nix flakes ignore untracked files)
# git add .sops.yaml hosts/homelab/secrets.yaml

nh os switch
```

---

## Daily editing (on `nixos-homelab`)
Edit `hosts/homelab/secrets.yaml`, save, commit, and run `nh os switch` (`restartUnits` automatically restarts any service whose secret changed):

```bash
SOPS_AGE_KEY="$(sudo nix run nixpkgs#ssh-to-age -- -private-key -i /etc/ssh/ssh_host_ed25519_key)" nix run nixpkgs#sops -- hosts/homelab/secrets.yaml
```

*(Never run `sudo sops ...` directly — it changes file ownership in the Git repo to `root:root`.)*

---

## Migrating services to `sops-nix` (Patterns & Daily Reference)

First add the secret values into `hosts/homelab/secrets.yaml`:

```bash
SOPS_AGE_KEY="$(sudo nix run nixpkgs#ssh-to-age -- -private-key -i /etc/ssh/ssh_host_ed25519_key)" nix run nixpkgs#sops -- hosts/homelab/secrets.yaml
```

Then pick the pattern that matches how the service reads its secrets.

---

### Pattern 1 — Single-value file (e.g. `grafana.nix`, `lldap.nix`, `borgmatic.nix`)
Use when a service expects **one secret per file** (via `*_file` or `$__file{...}`).

- Set `owner` / `group` if the service runs as a **non-root user** and reads the file itself.
- Set `restartUnits` so `nh os switch` restarts the service when the value changes (since the `/run/secrets/...` path string stays identical).

**Example (`hosts/homelab/services/monitoring/grafana.nix`):**

```nix
{ config, pkgs, myConstants, ... }:

{
  sops.secrets."grafana/secret_key" = {
    owner = "grafana";
    group = "grafana";
    mode = "0400";
    restartUnits = [ "grafana.service" ];
  };

  services.grafana = {
    enable = true;

    settings = {
      # ...
      security = {
        secret_key = "$__file{${config.sops.secrets."grafana/secret_key".path}}";
      };
      # ...
    };
  };
}
```

At runtime, `config.sops.secrets."grafana/secret_key".path` resolves to `/run/secrets/grafana/secret_key` (in RAM).

---

### Pattern 2 — Multi-key `.env` file (Docker `environmentFiles` / systemd `EnvironmentFile`)
Use for `homepage.nix`, `gatus.nix`, `immich.nix`, `authentik.nix`, `romm.nix`, `recyclarr.nix`, `whats-up-docker.nix`, `forgejo.nix`, `quartz.nix`, etc.

- Every `config.sops.placeholder."..."` must also be declared under `sops.secrets`.
- `sops.templates."<name>.env"` renders the `.env` file into RAM (`/run/secrets-rendered/<name>.env`).
- Default `0400 root:root` works because Docker and systemd (`root`) read `EnvironmentFile=` before starting the container or dropping privileges.
- Always set `restartUnits` (for Docker containers: `"docker-${myConstants.services.<svc>.containerName}.service"`).

**Example (`hosts/homelab/services/random/homepage.nix`):**

```nix
  sops.secrets = {
    "homepage/immich_key" = { };
    "homepage/authentik_key" = { };
    "homepage/sonarr_key" = { };
    "homepage/jellyfin_key" = { };
    "homepage/seerr_key" = { };
    "homepage/romm_key" = { };
    "homepage/komga_username" = { };
    "homepage/komga_password" = { };
    "homepage/komga_key" = { };
    "homepage/oidc_client_secret" = { };
    "homepage/auth_secret" = { };
  };

  sops.templates."homepage.env" = {
    restartUnits = [ "docker-${myConstants.services.homepage.containerName}.service" ];
    content = ''
      HOMEPAGE_VAR_IMMICH_KEY=${config.sops.placeholder."homepage/immich_key"}
      HOMEPAGE_VAR_AUTHENTIK_KEY=${config.sops.placeholder."homepage/authentik_key"}
      HOMEPAGE_VAR_SONARR_KEY=${config.sops.placeholder."homepage/sonarr_key"}
      HOMEPAGE_VAR_JELLYFIN_KEY=${config.sops.placeholder."homepage/jellyfin_key"}
      HOMEPAGE_VAR_SEERR_KEY=${config.sops.placeholder."homepage/seerr_key"}
      HOMEPAGE_VAR_ROMM_KEY=${config.sops.placeholder."homepage/romm_key"}
      HOMEPAGE_VAR_KOMGA_USERNAME=${config.sops.placeholder."homepage/komga_username"}
      HOMEPAGE_VAR_KOMGA_PASSWORD=${config.sops.placeholder."homepage/komga_password"}
      HOMEPAGE_VAR_KOMGA_KEY=${config.sops.placeholder."homepage/komga_key"}
      HOMEPAGE_OIDC_CLIENT_SECRET=${config.sops.placeholder."homepage/oidc_client_secret"}
      HOMEPAGE_AUTH_SECRET=${config.sops.placeholder."homepage/auth_secret"}
    '';
  };
```

Then replace the container's `environmentFiles`:

```nix
    environmentFiles = [
      config.sops.templates."homepage.env".path
    ];
```

*(Never pass unrelated secrets into a template used by a non-root service like `marimo-git-sync` — give it its own tiny template containing only the token it needs.)*

---

### Pattern 3 — Standalone blob/JSON file (e.g. `cloudflared` `cert.json`)
Encrypt the whole file separately (add a matching rule in `.sops.yaml` first), then reference it with `sopsFile` and `format`:

```nix
  sops.secrets."cloudflared-cert" = {
    sopsFile = ./cloudflared-cert.json;
    format = "binary"; # or "json"
    restartUnits = [ "cloudflared-tunnel-<id>.service" ];
  };
```

Pass `config.sops.secrets."cloudflared-cert".path` to the service's `credentialsFile`.

---

### Daily checklist when migrating any service later
1. Add the new key(s) to `hosts/homelab/secrets.yaml` using `SOPS_AGE_KEY=... sops hosts/homelab/secrets.yaml`.
2. Add `sops.secrets` (and `sops.templates` for `.env` files) with `restartUnits` inside the service's `.nix` file.
3. Replace the old `/var/lib/services/...` path or hardcoded value with `config.sops.secrets.<name>.path` or `config.sops.templates."<name>.env".path`.
4. Ensure new files are tracked (`git add`), run `nh os switch`, verify the service works, then delete the old plaintext file.

---

## Recovery / Adding a new server
- **SSD dies:** Reinstall NixOS → get the new server public key (Step 2) → update `*homelab` in `.sops.yaml` → restore `AGE-SECRET-KEY-1...` from Bitwarden into `SOPS_AGE_KEY` and run `nix run nixpkgs#sops -- updatekeys hosts/homelab/secrets.yaml` → `nh os switch`.
- **Add a second server:** Add its `age1...` public key to `.sops.yaml` → run `sops updatekeys` using the Bitwarden admin key.



# To add other services

1. Add an entry in `modules/constants.nix`:
    ```nix
    services = {
        YOUR-SERVICE = {
            port = 3456;
            subdomain = "YOUR-SERVICE";
            version = "1.1.0"; # If using docker
        };
    }
    ```
2. Create your service file in `modules/services/YOUR-SERVICE.nix`
    - Module input = `{ config, pkgs, myConstants, ... }: `
    - Use your constants: `port = MyConstants.services.YOUR-SERVICE.port;` (for example)
3. Add that file in `hosts/HOST/configuration.nix` 
     ```nix
    imports = [
        ../../modules/services/scrutiny.nix
    ];
    ```
4. Add to `modules/services/caddy.nix` the following :
    - ```nix
        services.caddy = {
            virtualHosts = {
                # --- YOUR-SERVICE ---
                "http://${myConstants.services.YOUR-SERVICE.subdomain}.${domain}" = {
                    extraConfig = ''
                    log
                    ${authentikMiddleware} # Inject the auth logic ONLY IF USING REVERSE PROXY (OIDC manage on its own for example)
                    reverse_proxy 127.0.0.1:${toString myConstants.services.YOUR-SERVICE.port}
                    '';
              };
           };
        };
    ```
5. In Authentik
    1. create a provider 
        - Proxy or OAUTH/OIDC depending on the service
        - implicit consent
        - Transfer authentification (unique app)
        - https://YOUR-SERVICE.YOUR-DOMAIN.com 
    2. An application 
        - name=YOUR-SERVICE
    3. Add that to the Embedded Authentik Outpost
6. Optional : Add the link in the homepage to access it easily
7. Optional : Add that service to Uptime Kuma

If you have trouble by landing on a weird bugged page with an authentik error, verify that you added the applciation to the authentik outpost

If you find an empty page, you most likely forgot to update caddy.

# To update a docker service

1. Change the version in `constants.nix`
2. Execute `sudo nixos-rebuild switch --flake .#homelab --impure` and then the service must be rebooted

# To update a service

1. Update the lock :  `nix flake update SERVICE_NAME` (example: `nix flake update local-finance`)
2. Stop the service (`docker stop local-finance`)
3. Rebuild : `sudo nixos-rebuild switch --flake .#homelab --impure`

