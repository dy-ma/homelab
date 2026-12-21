-- Only the local database container gets the bootstrap superuser credential.
\getenv app_password APP_PASSWORD
CREATE ROLE authentik LOGIN PASSWORD :'app_password';
CREATE DATABASE authentik OWNER authentik;
