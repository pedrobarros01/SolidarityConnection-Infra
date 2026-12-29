SELECT 'CREATE DATABASE solidarity_connection_users'
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'solidarity_connection_users')\gexec

SELECT 'CREATE DATABASE campaign'
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'campaign')\gexec
