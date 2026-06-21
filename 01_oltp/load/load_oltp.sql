\set ON_ERROR_STOP on
SET search_path TO hr_oltp, public;

BEGIN;

CREATE SCHEMA IF NOT EXISTS staging;

DROP TABLE IF EXISTS staging.stg_employee;
CREATE TABLE staging.stg_employee (
    email text, first_name text, last_name text, department text,
    position_title text, seniority_level text, location_city text,
    location_country text, region text, hire_date text);

DROP TABLE IF EXISTS staging.stg_vacancy;
CREATE TABLE staging.stg_vacancy (
    vacancy_code text, position_title text, department text, seniority_level text,
    location_city text, location_country text, region text, employment_type text,
    recruiter_email text, hiring_manager_email text, headcount text,
    salary_min text, salary_max text, status text, opened_date text,
    closed_date text, required_skills text);

DROP TABLE IF EXISTS staging.stg_candidate;
CREATE TABLE staging.stg_candidate (
    email text, first_name text, last_name text, phone text, source text,
    location_city text, location_country text, region text, created_date text,
    skills text);

DROP TABLE IF EXISTS staging.stg_application;
CREATE TABLE staging.stg_application (
    candidate_email text, vacancy_code text, applied_date text, current_stage text,
    furthest_stage text, status text, offer_salary text, offer_currency text,
    offer_date text, offer_response_date text, offer_status text,
    offer_decline_reason text);

DROP TABLE IF EXISTS staging.stg_interview;
CREATE TABLE staging.stg_interview (
    candidate_email text, vacancy_code text, interviewer_email text, round_no text,
    interview_type text, scheduled_at text, result text, score text);

\copy staging.stg_employee    FROM '01_oltp/data/employees.csv'    WITH (FORMAT csv, HEADER true)
\copy staging.stg_vacancy     FROM '01_oltp/data/vacancies.csv'    WITH (FORMAT csv, HEADER true)
\copy staging.stg_candidate   FROM '01_oltp/data/candidates.csv'   WITH (FORMAT csv, HEADER true)
\copy staging.stg_application FROM '01_oltp/data/applications.csv'  WITH (FORMAT csv, HEADER true)
\copy staging.stg_interview   FROM '01_oltp/data/interviews.csv'   WITH (FORMAT csv, HEADER true)

INSERT INTO department (department_name, cost_center) VALUES
    ('Engineering','CC-100'), ('Data','CC-110'), ('Product','CC-120'),
    ('Design','CC-130'), ('Quality Assurance','CC-140'),
    ('Infrastructure','CC-150'), ('Talent Acquisition','CC-900')
ON CONFLICT (department_name) DO NOTHING;

INSERT INTO employment_type (type_name) VALUES
    ('Full-time'), ('Part-time'), ('Contract'), ('Internship')
ON CONFLICT (type_name) DO NOTHING;

INSERT INTO recruitment_stage (stage_name, stage_order, is_terminal) VALUES
    ('Applied',1,false), ('Screening',2,false), ('Phone Interview',3,false),
    ('Technical Interview',4,false), ('Onsite',5,false), ('Offer',6,false),
    ('Hired',7,true), ('Rejected',8,true), ('Withdrawn',9,true)
ON CONFLICT (stage_name) DO NOTHING;

INSERT INTO location (city, country, region)
SELECT DISTINCT city, country, region FROM (
    SELECT location_city AS city, location_country AS country, region FROM staging.stg_employee
    UNION SELECT location_city, location_country, region FROM staging.stg_vacancy
    UNION SELECT location_city, location_country, region FROM staging.stg_candidate
) g
ON CONFLICT (city, country) DO NOTHING;

INSERT INTO application_source (source_name)
SELECT DISTINCT source FROM staging.stg_candidate WHERE source <> ''
ON CONFLICT (source_name) DO NOTHING;

INSERT INTO skill (skill_name, skill_category)
SELECT DISTINCT split_part(tok,':',1), split_part(tok,':',2)
FROM (
    SELECT unnest(string_to_array(skills,'|')) AS tok
    FROM staging.stg_candidate WHERE skills <> ''
    UNION ALL
    SELECT unnest(string_to_array(required_skills,'|')) AS tok
    FROM staging.stg_vacancy WHERE required_skills <> ''
) s
WHERE tok <> ''
ON CONFLICT (skill_name) DO NOTHING;

INSERT INTO position (title, department_id, seniority_level)
SELECT DISTINCT p.title, d.department_id, p.seniority_level
FROM (
    SELECT position_title AS title, department, seniority_level FROM staging.stg_employee
    UNION SELECT position_title, department, seniority_level FROM staging.stg_vacancy
) p
JOIN department d ON d.department_name = p.department
ON CONFLICT (title, department_id, seniority_level) DO NOTHING;

INSERT INTO employee (first_name,last_name,email,department_id,position_id,location_id,hire_date)
SELECT e.first_name, e.last_name, e.email, d.department_id, p.position_id, l.location_id, e.hire_date::date
FROM staging.stg_employee e
JOIN department d ON d.department_name = e.department
JOIN position   p ON p.title = e.position_title AND p.department_id = d.department_id
                 AND p.seniority_level = e.seniority_level
JOIN location   l ON l.city = e.location_city AND l.country = e.location_country
ON CONFLICT (email) DO UPDATE
SET first_name=excluded.first_name, last_name=excluded.last_name,
    department_id=excluded.department_id, position_id=excluded.position_id,
    location_id=excluded.location_id, hire_date=excluded.hire_date
WHERE (employee.first_name, employee.last_name, employee.department_id,
       employee.position_id, employee.location_id, employee.hire_date)
   IS DISTINCT FROM
      (excluded.first_name, excluded.last_name, excluded.department_id,
       excluded.position_id, excluded.location_id, excluded.hire_date);

INSERT INTO vacancy (vacancy_code,position_id,location_id,employment_type_id,
                     recruiter_id,hiring_manager_id,headcount,salary_min,salary_max,
                     status,opened_date,closed_date)
SELECT v.vacancy_code, p.position_id, l.location_id, et.employment_type_id,
       r.employee_id, m.employee_id, v.headcount::smallint,
       v.salary_min::numeric, v.salary_max::numeric, v.status,
       v.opened_date::date, NULLIF(v.closed_date,'')::date
FROM staging.stg_vacancy v
JOIN department      d  ON d.department_name = v.department
JOIN position        p  ON p.title = v.position_title AND p.department_id = d.department_id
                       AND p.seniority_level = v.seniority_level
JOIN location        l  ON l.city = v.location_city AND l.country = v.location_country
JOIN employment_type et ON et.type_name = v.employment_type
JOIN employee        r  ON r.email = v.recruiter_email
JOIN employee        m  ON m.email = v.hiring_manager_email
ON CONFLICT (vacancy_code) DO UPDATE
SET position_id=excluded.position_id, location_id=excluded.location_id,
    employment_type_id=excluded.employment_type_id, recruiter_id=excluded.recruiter_id,
    hiring_manager_id=excluded.hiring_manager_id, headcount=excluded.headcount,
    salary_min=excluded.salary_min, salary_max=excluded.salary_max,
    status=excluded.status, opened_date=excluded.opened_date, closed_date=excluded.closed_date
WHERE (vacancy.position_id, vacancy.location_id, vacancy.employment_type_id,
       vacancy.recruiter_id, vacancy.hiring_manager_id, vacancy.headcount,
       vacancy.salary_min, vacancy.salary_max, vacancy.status,
       vacancy.opened_date, vacancy.closed_date)
   IS DISTINCT FROM
      (excluded.position_id, excluded.location_id, excluded.employment_type_id,
       excluded.recruiter_id, excluded.hiring_manager_id, excluded.headcount,
       excluded.salary_min, excluded.salary_max, excluded.status,
       excluded.opened_date, excluded.closed_date);

INSERT INTO candidate (first_name,last_name,email,phone,source_id,location_id,created_date)
SELECT c.first_name, c.last_name, c.email, NULLIF(c.phone,''), s.source_id, l.location_id, c.created_date::date
FROM staging.stg_candidate c
JOIN application_source s ON s.source_name = c.source
JOIN location           l ON l.city = c.location_city AND l.country = c.location_country
ON CONFLICT (email) DO UPDATE
SET first_name=excluded.first_name, last_name=excluded.last_name, phone=excluded.phone,
    source_id=excluded.source_id, location_id=excluded.location_id, created_date=excluded.created_date
WHERE (candidate.first_name, candidate.last_name, candidate.phone,
       candidate.source_id, candidate.location_id, candidate.created_date)
   IS DISTINCT FROM
      (excluded.first_name, excluded.last_name, excluded.phone,
       excluded.source_id, excluded.location_id, excluded.created_date);

INSERT INTO application (candidate_id,vacancy_id,applied_date,current_stage_id,status)
SELECT c.candidate_id, v.vacancy_id, a.applied_date::date, st.stage_id, a.status
FROM staging.stg_application a
JOIN candidate          c  ON c.email = a.candidate_email
JOIN vacancy            v  ON v.vacancy_code = a.vacancy_code
JOIN recruitment_stage  st ON st.stage_name = a.current_stage
ON CONFLICT (candidate_id, vacancy_id) DO UPDATE
SET applied_date=excluded.applied_date, current_stage_id=excluded.current_stage_id, status=excluded.status
WHERE (application.applied_date, application.current_stage_id, application.status)
   IS DISTINCT FROM (excluded.applied_date, excluded.current_stage_id, excluded.status);

INSERT INTO interview (application_id,interviewer_id,round_no,interview_type,scheduled_at,result,score)
SELECT ap.application_id, emp.employee_id, i.round_no::smallint, i.interview_type,
       i.scheduled_at::timestamp, i.result, NULLIF(i.score,'')::smallint
FROM staging.stg_interview i
JOIN candidate   c   ON c.email = i.candidate_email
JOIN vacancy     v   ON v.vacancy_code = i.vacancy_code
JOIN application ap  ON ap.candidate_id = c.candidate_id AND ap.vacancy_id = v.vacancy_id
JOIN employee    emp ON emp.email = i.interviewer_email
ON CONFLICT (application_id, round_no) DO UPDATE
SET interviewer_id=excluded.interviewer_id, interview_type=excluded.interview_type,
    scheduled_at=excluded.scheduled_at, result=excluded.result, score=excluded.score
WHERE (interview.interviewer_id, interview.interview_type, interview.scheduled_at,
       interview.result, interview.score)
   IS DISTINCT FROM
      (excluded.interviewer_id, excluded.interview_type, excluded.scheduled_at,
       excluded.result, excluded.score);

INSERT INTO job_offer (application_id,offered_salary,currency,offer_date,response_date,status,decline_reason)
SELECT ap.application_id, a.offer_salary::numeric, a.offer_currency, a.offer_date::date,
       NULLIF(a.offer_response_date,'')::date, a.offer_status, NULLIF(a.offer_decline_reason,'')
FROM staging.stg_application a
JOIN candidate   c  ON c.email = a.candidate_email
JOIN vacancy     v  ON v.vacancy_code = a.vacancy_code
JOIN application ap ON ap.candidate_id = c.candidate_id AND ap.vacancy_id = v.vacancy_id
WHERE a.offer_status <> ''
ON CONFLICT (application_id) DO UPDATE
SET offered_salary=excluded.offered_salary, currency=excluded.currency,
    offer_date=excluded.offer_date, response_date=excluded.response_date,
    status=excluded.status, decline_reason=excluded.decline_reason
WHERE (job_offer.offered_salary, job_offer.currency, job_offer.offer_date,
       job_offer.response_date, job_offer.status, job_offer.decline_reason)
   IS DISTINCT FROM
      (excluded.offered_salary, excluded.currency, excluded.offer_date,
       excluded.response_date, excluded.status, excluded.decline_reason);

INSERT INTO candidate_skill (candidate_id,skill_id,proficiency_level,years_experience)
SELECT c.candidate_id, sk.skill_id, split_part(tok,':',3), split_part(tok,':',4)::smallint
FROM staging.stg_candidate cs
CROSS JOIN LATERAL unnest(string_to_array(cs.skills,'|')) AS tok
JOIN candidate c  ON c.email = cs.email
JOIN skill     sk ON sk.skill_name = split_part(tok,':',1)
WHERE cs.skills <> '' AND tok <> ''
ON CONFLICT (candidate_id, skill_id) DO UPDATE
SET proficiency_level=excluded.proficiency_level, years_experience=excluded.years_experience
WHERE (candidate_skill.proficiency_level, candidate_skill.years_experience)
   IS DISTINCT FROM (excluded.proficiency_level, excluded.years_experience);

INSERT INTO vacancy_skill (vacancy_id,skill_id,is_required)
SELECT v.vacancy_id, sk.skill_id, (split_part(tok,':',3) = '1')
FROM staging.stg_vacancy vs
CROSS JOIN LATERAL unnest(string_to_array(vs.required_skills,'|')) AS tok
JOIN vacancy v  ON v.vacancy_code = vs.vacancy_code
JOIN skill   sk ON sk.skill_name = split_part(tok,':',1)
WHERE vs.required_skills <> '' AND tok <> ''
ON CONFLICT (vacancy_id, skill_id) DO UPDATE
SET is_required = excluded.is_required
WHERE vacancy_skill.is_required IS DISTINCT FROM excluded.is_required;

INSERT INTO application_stage_history (application_id, stage_id, entered_at, exited_at)
SELECT ap.application_id, s.stage_id,
       a.applied_date::timestamp + ((s.stage_order - 1) * INTERVAL '5 day'),
       CASE WHEN a.status = 'Active' AND s.stage_order = fr.stage_order
            THEN NULL
            ELSE a.applied_date::timestamp + ((s.stage_order - 1) * INTERVAL '5 day') + INTERVAL '5 day'
       END
FROM staging.stg_application a
JOIN candidate         c  ON c.email = a.candidate_email
JOIN vacancy           v  ON v.vacancy_code = a.vacancy_code
JOIN application       ap ON ap.candidate_id = c.candidate_id AND ap.vacancy_id = v.vacancy_id
JOIN recruitment_stage fr ON fr.stage_name = a.furthest_stage
JOIN recruitment_stage s  ON s.stage_order <= fr.stage_order AND s.is_terminal = false
ON CONFLICT (application_id, stage_id) DO NOTHING;

INSERT INTO application_stage_history (application_id, stage_id, entered_at, exited_at)
SELECT ap.application_id, term.stage_id,
       a.applied_date::timestamp + ((fr.stage_order + 1) * INTERVAL '5 day'),
       NULL
FROM staging.stg_application a
JOIN candidate         c    ON c.email = a.candidate_email
JOIN vacancy           v    ON v.vacancy_code = a.vacancy_code
JOIN application       ap   ON ap.candidate_id = c.candidate_id AND ap.vacancy_id = v.vacancy_id
JOIN recruitment_stage fr   ON fr.stage_name = a.furthest_stage
JOIN recruitment_stage term ON term.stage_name = a.status
WHERE a.status IN ('Hired','Rejected','Withdrawn')
ON CONFLICT (application_id, stage_id) DO NOTHING;

COMMIT;

SELECT 'location'        AS table_name, count(*) FROM location
UNION ALL SELECT 'department',        count(*) FROM department
UNION ALL SELECT 'employment_type',   count(*) FROM employment_type
UNION ALL SELECT 'recruitment_stage', count(*) FROM recruitment_stage
UNION ALL SELECT 'application_source',count(*) FROM application_source
UNION ALL SELECT 'skill',             count(*) FROM skill
UNION ALL SELECT 'position',          count(*) FROM position
UNION ALL SELECT 'employee',          count(*) FROM employee
UNION ALL SELECT 'vacancy',           count(*) FROM vacancy
UNION ALL SELECT 'candidate',         count(*) FROM candidate
UNION ALL SELECT 'application',       count(*) FROM application
UNION ALL SELECT 'interview',         count(*) FROM interview
UNION ALL SELECT 'job_offer',         count(*) FROM job_offer
UNION ALL SELECT 'candidate_skill',   count(*) FROM candidate_skill
UNION ALL SELECT 'vacancy_skill',     count(*) FROM vacancy_skill
UNION ALL SELECT 'application_stage_history', count(*) FROM application_stage_history
ORDER BY table_name;
