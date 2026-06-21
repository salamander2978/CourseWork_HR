DROP SCHEMA IF EXISTS hr_olap CASCADE;
CREATE SCHEMA hr_olap;
SET search_path TO hr_olap;

CREATE TABLE dim_date (
    date_key   INT PRIMARY KEY,
    full_date  DATE NOT NULL,
    day        SMALLINT NOT NULL,
    day_name   VARCHAR(10) NOT NULL,
    week       SMALLINT NOT NULL,
    month      SMALLINT NOT NULL,
    month_name VARCHAR(10) NOT NULL,
    quarter    SMALLINT NOT NULL,
    year       SMALLINT NOT NULL,
    is_weekend BOOLEAN NOT NULL
);

CREATE TABLE dim_country (
    country_key  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    country_name VARCHAR(80) NOT NULL UNIQUE,
    region       VARCHAR(40) NOT NULL
);

CREATE TABLE dim_location (
    location_key INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    city         VARCHAR(80) NOT NULL,
    country_key  INT NOT NULL REFERENCES dim_country(country_key),
    CONSTRAINT uq_dim_location UNIQUE (city, country_key)
);

CREATE TABLE dim_department (
    department_key  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    department_name VARCHAR(80) NOT NULL UNIQUE,
    cost_center     VARCHAR(20) NOT NULL
);

CREATE TABLE dim_position (
    position_key    INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    title           VARCHAR(80) NOT NULL,
    seniority_level VARCHAR(20) NOT NULL,
    department_key  INT NOT NULL REFERENCES dim_department(department_key),
    CONSTRAINT uq_dim_position UNIQUE (title, seniority_level, department_key)
);

CREATE TABLE dim_source (
    source_key  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_name VARCHAR(60) NOT NULL UNIQUE
);

CREATE TABLE dim_stage (
    stage_key   INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    stage_name  VARCHAR(40) NOT NULL UNIQUE,
    stage_order SMALLINT NOT NULL,
    is_terminal BOOLEAN NOT NULL
);

CREATE TABLE dim_skill (
    skill_key      INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    skill_name     VARCHAR(60) NOT NULL UNIQUE,
    skill_category VARCHAR(40) NOT NULL
);

CREATE TABLE dim_employee (
    employee_key INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    employee_bk  VARCHAR(120) NOT NULL UNIQUE,
    full_name    VARCHAR(120) NOT NULL,
    department_key INT NOT NULL REFERENCES dim_department(department_key)
);

CREATE TABLE dim_candidate (
    candidate_key INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    candidate_bk  VARCHAR(120) NOT NULL UNIQUE,
    full_name     VARCHAR(120) NOT NULL,
    source_key    INT NOT NULL REFERENCES dim_source(source_key),
    location_key  INT NOT NULL REFERENCES dim_location(location_key)
);

CREATE TABLE dim_vacancy (
    vacancy_key   INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    vacancy_bk    VARCHAR(20) NOT NULL,
    position_key  INT NOT NULL REFERENCES dim_position(position_key),
    location_key  INT NOT NULL REFERENCES dim_location(location_key),
    employment_type VARCHAR(40) NOT NULL,
    headcount     SMALLINT NOT NULL,
    salary_min    NUMERIC(10,2) NOT NULL,
    salary_max    NUMERIC(10,2) NOT NULL,
    status        VARCHAR(20) NOT NULL,

    valid_from    DATE NOT NULL,
    valid_to      DATE NOT NULL DEFAULT DATE '9999-12-31',
    is_current    BOOLEAN NOT NULL DEFAULT TRUE,
    row_hash      TEXT NOT NULL,
    CONSTRAINT uq_dim_vacancy_version UNIQUE (vacancy_bk, valid_from)
);
CREATE INDEX ix_dim_vacancy_current ON dim_vacancy(vacancy_bk) WHERE is_current;

CREATE TABLE bridge_candidate_skill (
    candidate_key    INT NOT NULL REFERENCES dim_candidate(candidate_key),
    skill_key        INT NOT NULL REFERENCES dim_skill(skill_key),
    proficiency_level VARCHAR(20) NOT NULL,
    years_experience SMALLINT NOT NULL,
    CONSTRAINT pk_bridge_candidate_skill PRIMARY KEY (candidate_key, skill_key)
);

CREATE TABLE fact_application (
    application_bk   INT PRIMARY KEY,
    applied_date_key INT NOT NULL REFERENCES dim_date(date_key),
    candidate_key    INT NOT NULL REFERENCES dim_candidate(candidate_key),
    vacancy_key      INT NOT NULL REFERENCES dim_vacancy(vacancy_key),
    source_key       INT NOT NULL REFERENCES dim_source(source_key),
    final_stage_key  INT NOT NULL REFERENCES dim_stage(stage_key),
    recruiter_key    INT NOT NULL REFERENCES dim_employee(employee_key),

    application_count SMALLINT NOT NULL DEFAULT 1,
    interview_count   SMALLINT NOT NULL DEFAULT 0,
    is_hired          SMALLINT NOT NULL DEFAULT 0,
    is_rejected       SMALLINT NOT NULL DEFAULT 0,
    is_offer          SMALLINT NOT NULL DEFAULT 0,
    time_to_hire_days INT,
    offered_salary    NUMERIC(10,2)
);

CREATE TABLE fact_interview (
    interview_bk     INT PRIMARY KEY,
    interview_date_key INT NOT NULL REFERENCES dim_date(date_key),
    candidate_key    INT NOT NULL REFERENCES dim_candidate(candidate_key),
    vacancy_key      INT NOT NULL REFERENCES dim_vacancy(vacancy_key),
    interviewer_key  INT NOT NULL REFERENCES dim_employee(employee_key),
    round_no         SMALLINT NOT NULL,
    interview_type   VARCHAR(30) NOT NULL,

    interview_count  SMALLINT NOT NULL DEFAULT 1,
    score            SMALLINT,
    passed           SMALLINT NOT NULL DEFAULT 0
);

CREATE TABLE fact_recruitment_daily (
    date_key             INT NOT NULL REFERENCES dim_date(date_key),
    vacancy_key          INT NOT NULL REFERENCES dim_vacancy(vacancy_key),
    source_key           INT NOT NULL REFERENCES dim_source(source_key),

    applications_received INT NOT NULL DEFAULT 0,
    interviews_conducted  INT NOT NULL DEFAULT 0,
    offers_extended       INT NOT NULL DEFAULT 0,
    hires_count           INT NOT NULL DEFAULT 0,
    rejections_count      INT NOT NULL DEFAULT 0,
    avg_interview_score   NUMERIC(4,2),
    CONSTRAINT pk_fact_recruitment_daily PRIMARY KEY (date_key, vacancy_key, source_key)
);

CREATE INDEX ix_fa_vacancy   ON fact_application(vacancy_key);
CREATE INDEX ix_fa_candidate ON fact_application(candidate_key);
CREATE INDEX ix_fi_vacancy   ON fact_interview(vacancy_key);
