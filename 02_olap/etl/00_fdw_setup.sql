\set ON_ERROR_STOP on

CREATE EXTENSION IF NOT EXISTS postgres_fdw;

DROP SERVER IF EXISTS oltp_server CASCADE;
CREATE SERVER oltp_server
    FOREIGN DATA WRAPPER postgres_fdw
    OPTIONS (host '127.0.0.1', port '5432', dbname 'hr_oltp');

CREATE USER MAPPING FOR CURRENT_USER
    SERVER oltp_server
    OPTIONS (user 'postgres', password 'postgres');

DROP SCHEMA IF EXISTS oltp_src CASCADE;
CREATE SCHEMA oltp_src;

IMPORT FOREIGN SCHEMA hr_oltp
    FROM SERVER oltp_server
    INTO oltp_src;

SELECT foreign_table_name
FROM information_schema.foreign_tables
WHERE foreign_table_schema = 'oltp_src'
ORDER BY foreign_table_name;
