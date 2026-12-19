-- Runs once, when the container starts on an empty volume. Local development only: the passwords are the dev defaults.
-- One role and one schema per service. A role owns its schema and has no rights on the other one.
CREATE ROLE bank LOGIN PASSWORD 'bank';
CREATE ROLE atm LOGIN PASSWORD 'atm';

REVOKE ALL ON DATABASE banking FROM PUBLIC;
REVOKE ALL ON SCHEMA public FROM PUBLIC;
GRANT CONNECT ON DATABASE banking TO bank, atm;

CREATE SCHEMA bank AUTHORIZATION bank;
CREATE SCHEMA atm AUTHORIZATION atm;
