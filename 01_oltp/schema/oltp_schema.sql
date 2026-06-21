DROP SCHEMA IF EXISTS hr_oltp CASCADE;
CREATE SCHEMA hr_oltp;
SET search_path TO hr_oltp;

CREATE TABLE location (
    location_id   INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    city          VARCHAR(80)  NOT NULL,
    country       VARCHAR(80)  NOT NULL,
    region        VARCHAR(40)  NOT NULL,
    CONSTRAINT uq_location UNIQUE (city, country)
);

CREATE TABLE department (
    department_id   INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    department_name VARCHAR(80) NOT NULL,
    cost_center     VARCHAR(20) NOT NULL,
    CONSTRAINT uq_department_name UNIQUE (department_name)
);

CREATE TABLE employment_type (
    employment_type_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    type_name          VARCHAR(40) NOT NULL,
    CONSTRAINT uq_employment_type UNIQUE (type_name)
);

CREATE TABLE recruitment_stage (
    stage_id    INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    stage_name  VARCHAR(40) NOT NULL,
    stage_order SMALLINT    NOT NULL,
    is_terminal BOOLEAN     NOT NULL DEFAULT FALSE,
    CONSTRAINT uq_stage_name  UNIQUE (stage_name),
    CONSTRAINT uq_stage_order UNIQUE (stage_order)
);

CREATE TABLE application_source (
    source_id   INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_name VARCHAR(60) NOT NULL,
    CONSTRAINT uq_source_name UNIQUE (source_name)
);

CREATE TABLE skill (
    skill_id       INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    skill_name     VARCHAR(60) NOT NULL,
    skill_category VARCHAR(40) NOT NULL,
    CONSTRAINT uq_skill_name UNIQUE (skill_name)
);

CREATE TABLE position (
    position_id     INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    title           VARCHAR(80) NOT NULL,
    department_id   INT NOT NULL REFERENCES department(department_id),
    seniority_level VARCHAR(20) NOT NULL,
    CONSTRAINT uq_position UNIQUE (title, department_id, seniority_level)
);

CREATE TABLE employee (
    employee_id   INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    first_name    VARCHAR(60) NOT NULL,
    last_name     VARCHAR(60) NOT NULL,
    email         VARCHAR(120) NOT NULL,
    department_id INT NOT NULL REFERENCES department(department_id),
    position_id   INT NOT NULL REFERENCES position(position_id),
    location_id   INT NOT NULL REFERENCES location(location_id),
    hire_date     DATE NOT NULL,
    is_active     BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_employee_email UNIQUE (email)
);

CREATE TABLE vacancy (
    vacancy_id         INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    vacancy_code       VARCHAR(20) NOT NULL,
    position_id        INT NOT NULL REFERENCES position(position_id),
    location_id        INT NOT NULL REFERENCES location(location_id),
    employment_type_id INT NOT NULL REFERENCES employment_type(employment_type_id),
    recruiter_id       INT NOT NULL REFERENCES employee(employee_id),
    hiring_manager_id  INT NOT NULL REFERENCES employee(employee_id),
    headcount          SMALLINT NOT NULL DEFAULT 1,
    salary_min         NUMERIC(10,2) NOT NULL,
    salary_max         NUMERIC(10,2) NOT NULL,
    status             VARCHAR(20) NOT NULL,
    opened_date        DATE NOT NULL,
    closed_date        DATE,
    CONSTRAINT uq_vacancy_code  UNIQUE (vacancy_code),
    CONSTRAINT ck_vacancy_salary CHECK (salary_min <= salary_max),
    CONSTRAINT ck_vacancy_headcount CHECK (headcount >= 1),
    CONSTRAINT ck_vacancy_dates CHECK (closed_date IS NULL OR closed_date >= opened_date)
);

CREATE TABLE candidate (
    candidate_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    first_name   VARCHAR(60)  NOT NULL,
    last_name    VARCHAR(60)  NOT NULL,
    email        VARCHAR(120) NOT NULL,
    phone        VARCHAR(30),
    source_id    INT NOT NULL REFERENCES application_source(source_id),
    location_id  INT NOT NULL REFERENCES location(location_id),
    created_date DATE NOT NULL,
    CONSTRAINT uq_candidate_email UNIQUE (email)
);

CREATE TABLE application (
    application_id   INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    candidate_id     INT NOT NULL REFERENCES candidate(candidate_id),
    vacancy_id       INT NOT NULL REFERENCES vacancy(vacancy_id),
    applied_date     DATE NOT NULL,
    current_stage_id INT NOT NULL REFERENCES recruitment_stage(stage_id),
    status           VARCHAR(20) NOT NULL,
    CONSTRAINT uq_application UNIQUE (candidate_id, vacancy_id)
);

CREATE TABLE interview (
    interview_id   INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    application_id INT NOT NULL REFERENCES application(application_id),
    interviewer_id INT NOT NULL REFERENCES employee(employee_id),
    round_no       SMALLINT NOT NULL,
    interview_type VARCHAR(30) NOT NULL,
    scheduled_at   TIMESTAMP NOT NULL,
    result         VARCHAR(20) NOT NULL,
    score          SMALLINT,
    CONSTRAINT uq_interview_round UNIQUE (application_id, round_no),
    CONSTRAINT ck_interview_score CHECK (score IS NULL OR score BETWEEN 1 AND 10)
);

CREATE TABLE job_offer (
    offer_id       INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    application_id INT NOT NULL REFERENCES application(application_id),
    offered_salary NUMERIC(10,2) NOT NULL,
    currency       CHAR(3) NOT NULL DEFAULT 'USD',
    offer_date     DATE NOT NULL,
    response_date  DATE,
    status         VARCHAR(20) NOT NULL,
    decline_reason VARCHAR(120),
    CONSTRAINT uq_offer_application UNIQUE (application_id),
    CONSTRAINT ck_offer_dates CHECK (response_date IS NULL OR response_date >= offer_date)
);

CREATE TABLE candidate_skill (
    candidate_id     INT NOT NULL REFERENCES candidate(candidate_id),
    skill_id         INT NOT NULL REFERENCES skill(skill_id),
    proficiency_level VARCHAR(20) NOT NULL,
    years_experience SMALLINT NOT NULL DEFAULT 0,
    CONSTRAINT pk_candidate_skill PRIMARY KEY (candidate_id, skill_id),
    CONSTRAINT ck_cs_years CHECK (years_experience >= 0)
);

CREATE TABLE vacancy_skill (
    vacancy_id  INT NOT NULL REFERENCES vacancy(vacancy_id),
    skill_id    INT NOT NULL REFERENCES skill(skill_id),
    is_required BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT pk_vacancy_skill PRIMARY KEY (vacancy_id, skill_id)
);

CREATE TABLE application_stage_history (
    history_id     INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    application_id INT NOT NULL REFERENCES application(application_id),
    stage_id       INT NOT NULL REFERENCES recruitment_stage(stage_id),
    entered_at     TIMESTAMP NOT NULL,
    exited_at      TIMESTAMP,
    CONSTRAINT uq_stage_history UNIQUE (application_id, stage_id),
    CONSTRAINT ck_history_dates CHECK (exited_at IS NULL OR exited_at >= entered_at)
);

CREATE INDEX ix_application_vacancy   ON application(vacancy_id);
CREATE INDEX ix_application_candidate ON application(candidate_id);
CREATE INDEX ix_application_stage     ON application(current_stage_id);
CREATE INDEX ix_interview_application ON interview(application_id);
CREATE INDEX ix_vacancy_position      ON vacancy(position_id);
CREATE INDEX ix_candidate_source      ON candidate(source_id);
