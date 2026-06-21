\set ON_ERROR_STOP on
SET search_path TO hr_olap, public;

BEGIN;

INSERT INTO dim_date (date_key, full_date, day, day_name, week, month, month_name, quarter, year, is_weekend)
SELECT to_char(d,'YYYYMMDD')::int, d::date,
       extract(day from d)::smallint,
       trim(to_char(d,'Day')),
       extract(week from d)::smallint,
       extract(month from d)::smallint,
       trim(to_char(d,'Month')),
       extract(quarter from d)::smallint,
       extract(year from d)::smallint,
       extract(isodow from d) IN (6,7)
FROM generate_series(DATE '2021-01-01', DATE '2026-12-31', INTERVAL '1 day') d
ON CONFLICT (date_key) DO NOTHING;

INSERT INTO dim_country (country_name, region)
SELECT DISTINCT country, region FROM oltp_src.location
ON CONFLICT (country_name) DO NOTHING;

INSERT INTO dim_location (city, country_key)
SELECT DISTINCT ol.city, dc.country_key
FROM oltp_src.location ol
JOIN dim_country dc ON dc.country_name = ol.country
ON CONFLICT (city, country_key) DO NOTHING;

INSERT INTO dim_department (department_name, cost_center)
SELECT department_name, cost_center FROM oltp_src.department
ON CONFLICT (department_name) DO NOTHING;

INSERT INTO dim_position (title, seniority_level, department_key)
SELECT p.title, p.seniority_level, dd.department_key
FROM oltp_src.position p
JOIN oltp_src.department od ON od.department_id = p.department_id
JOIN dim_department dd ON dd.department_name = od.department_name
ON CONFLICT (title, seniority_level, department_key) DO NOTHING;

INSERT INTO dim_source (source_name)
SELECT source_name FROM oltp_src.application_source
ON CONFLICT (source_name) DO NOTHING;

INSERT INTO dim_stage (stage_name, stage_order, is_terminal)
SELECT stage_name, stage_order, is_terminal FROM oltp_src.recruitment_stage
ON CONFLICT (stage_name) DO NOTHING;

INSERT INTO dim_skill (skill_name, skill_category)
SELECT skill_name, skill_category FROM oltp_src.skill
ON CONFLICT (skill_name) DO NOTHING;

INSERT INTO dim_employee (employee_bk, full_name, department_key)
SELECT e.email, e.first_name || ' ' || e.last_name, dd.department_key
FROM oltp_src.employee e
JOIN oltp_src.department od ON od.department_id = e.department_id
JOIN dim_department dd ON dd.department_name = od.department_name
ON CONFLICT (employee_bk) DO UPDATE
SET full_name = excluded.full_name, department_key = excluded.department_key
WHERE (dim_employee.full_name, dim_employee.department_key)
   IS DISTINCT FROM (excluded.full_name, excluded.department_key);

INSERT INTO dim_candidate (candidate_bk, full_name, source_key, location_key)
SELECT c.email, c.first_name || ' ' || c.last_name, ds.source_key, dl.location_key
FROM oltp_src.candidate c
JOIN oltp_src.application_source osr ON osr.source_id = c.source_id
JOIN dim_source ds  ON ds.source_name = osr.source_name
JOIN oltp_src.location ol ON ol.location_id = c.location_id
JOIN dim_country  dco ON dco.country_name = ol.country
JOIN dim_location dl  ON dl.city = ol.city AND dl.country_key = dco.country_key
ON CONFLICT (candidate_bk) DO UPDATE
SET full_name = excluded.full_name, source_key = excluded.source_key,
    location_key = excluded.location_key
WHERE (dim_candidate.full_name, dim_candidate.source_key, dim_candidate.location_key)
   IS DISTINCT FROM (excluded.full_name, excluded.source_key, excluded.location_key);

CREATE TEMP TABLE src_vac ON COMMIT DROP AS
SELECT v.vacancy_code AS vacancy_bk,
       dp.position_key,
       dl.location_key,
       et.type_name      AS employment_type,
       v.headcount::smallint AS headcount,
       v.salary_min, v.salary_max, v.status,
       v.opened_date,
       md5(concat_ws('|', dp.position_key, dl.location_key, et.type_name,
                          v.headcount, v.salary_min, v.salary_max, v.status)) AS row_hash
FROM oltp_src.vacancy v
JOIN oltp_src.position p   ON p.position_id = v.position_id
JOIN oltp_src.department od ON od.department_id = p.department_id
JOIN dim_department dd      ON dd.department_name = od.department_name
JOIN dim_position  dp       ON dp.title = p.title AND dp.seniority_level = p.seniority_level
                           AND dp.department_key = dd.department_key
JOIN oltp_src.employment_type et ON et.employment_type_id = v.employment_type_id
JOIN oltp_src.location ol   ON ol.location_id = v.location_id
JOIN dim_country  dc        ON dc.country_name = ol.country
JOIN dim_location dl        ON dl.city = ol.city AND dl.country_key = dc.country_key;

UPDATE dim_vacancy d
SET valid_to = CURRENT_DATE - 1, is_current = false
FROM src_vac s
WHERE d.vacancy_bk = s.vacancy_bk
  AND d.is_current
  AND d.row_hash <> s.row_hash;

INSERT INTO dim_vacancy (vacancy_bk, position_key, location_key, employment_type,
                         headcount, salary_min, salary_max, status,
                         valid_from, valid_to, is_current, row_hash)
SELECT s.vacancy_bk, s.position_key, s.location_key, s.employment_type,
       s.headcount, s.salary_min, s.salary_max, s.status,
       CASE WHEN EXISTS (SELECT 1 FROM dim_vacancy d2 WHERE d2.vacancy_bk = s.vacancy_bk)
            THEN CURRENT_DATE ELSE s.opened_date END,
       DATE '9999-12-31', true, s.row_hash
FROM src_vac s
LEFT JOIN dim_vacancy d ON d.vacancy_bk = s.vacancy_bk AND d.is_current
WHERE d.vacancy_bk IS NULL;

INSERT INTO bridge_candidate_skill (candidate_key, skill_key, proficiency_level, years_experience)
SELECT dca.candidate_key, dsk.skill_key, cs.proficiency_level, cs.years_experience
FROM oltp_src.candidate_skill cs
JOIN oltp_src.candidate oc ON oc.candidate_id = cs.candidate_id
JOIN dim_candidate dca ON dca.candidate_bk = oc.email
JOIN oltp_src.skill osk ON osk.skill_id = cs.skill_id
JOIN dim_skill dsk ON dsk.skill_name = osk.skill_name
ON CONFLICT (candidate_key, skill_key) DO UPDATE
SET proficiency_level = excluded.proficiency_level, years_experience = excluded.years_experience
WHERE (bridge_candidate_skill.proficiency_level, bridge_candidate_skill.years_experience)
   IS DISTINCT FROM (excluded.proficiency_level, excluded.years_experience);

INSERT INTO fact_application (application_bk, applied_date_key, candidate_key, vacancy_key,
                              source_key, final_stage_key, recruiter_key,
                              application_count, interview_count, is_hired, is_rejected,
                              is_offer, time_to_hire_days, offered_salary)
SELECT a.application_id,
       to_char(a.applied_date,'YYYYMMDD')::int,
       dca.candidate_key,
       dv.vacancy_key,
       dca.source_key,
       dst.stage_key,
       demp.employee_key,
       1,
       COALESCE(iv.cnt, 0),
       CASE WHEN a.status = 'Hired'    THEN 1 ELSE 0 END,
       CASE WHEN a.status = 'Rejected' THEN 1 ELSE 0 END,
       CASE WHEN jo.application_id IS NOT NULL THEN 1 ELSE 0 END,
       CASE WHEN a.status = 'Hired' AND jo.response_date IS NOT NULL
            THEN (jo.response_date - a.applied_date) END,
       jo.offered_salary
FROM oltp_src.application a
JOIN oltp_src.candidate oc   ON oc.candidate_id = a.candidate_id
JOIN dim_candidate dca        ON dca.candidate_bk = oc.email
JOIN oltp_src.vacancy ov      ON ov.vacancy_id = a.vacancy_id
JOIN dim_vacancy dv           ON dv.vacancy_bk = ov.vacancy_code AND dv.is_current
JOIN oltp_src.recruitment_stage os ON os.stage_id = a.current_stage_id
JOIN dim_stage dst            ON dst.stage_name = os.stage_name
JOIN oltp_src.employee orc    ON orc.employee_id = ov.recruiter_id
JOIN dim_employee demp        ON demp.employee_bk = orc.email
LEFT JOIN (SELECT application_id, count(*) cnt FROM oltp_src.interview GROUP BY application_id) iv
       ON iv.application_id = a.application_id
LEFT JOIN oltp_src.job_offer jo ON jo.application_id = a.application_id
ON CONFLICT (application_bk) DO UPDATE
SET applied_date_key=excluded.applied_date_key, candidate_key=excluded.candidate_key,
    vacancy_key=excluded.vacancy_key, source_key=excluded.source_key,
    final_stage_key=excluded.final_stage_key, recruiter_key=excluded.recruiter_key,
    interview_count=excluded.interview_count, is_hired=excluded.is_hired,
    is_rejected=excluded.is_rejected, is_offer=excluded.is_offer,
    time_to_hire_days=excluded.time_to_hire_days, offered_salary=excluded.offered_salary
WHERE (fact_application.applied_date_key, fact_application.candidate_key, fact_application.vacancy_key,
       fact_application.source_key, fact_application.final_stage_key, fact_application.recruiter_key,
       fact_application.interview_count, fact_application.is_hired, fact_application.is_rejected,
       fact_application.is_offer, fact_application.time_to_hire_days, fact_application.offered_salary)
   IS DISTINCT FROM
      (excluded.applied_date_key, excluded.candidate_key, excluded.vacancy_key,
       excluded.source_key, excluded.final_stage_key, excluded.recruiter_key,
       excluded.interview_count, excluded.is_hired, excluded.is_rejected,
       excluded.is_offer, excluded.time_to_hire_days, excluded.offered_salary);

INSERT INTO fact_interview (interview_bk, interview_date_key, candidate_key, vacancy_key,
                            interviewer_key, round_no, interview_type,
                            interview_count, score, passed)
SELECT i.interview_id,
       to_char(i.scheduled_at::date,'YYYYMMDD')::int,
       dca.candidate_key, dv.vacancy_key, dint.employee_key,
       i.round_no, i.interview_type,
       1, i.score,
       CASE WHEN i.result = 'Pass' THEN 1 ELSE 0 END
FROM oltp_src.interview i
JOIN oltp_src.application a  ON a.application_id = i.application_id
JOIN oltp_src.candidate oc  ON oc.candidate_id = a.candidate_id
JOIN dim_candidate dca       ON dca.candidate_bk = oc.email
JOIN oltp_src.vacancy ov     ON ov.vacancy_id = a.vacancy_id
JOIN dim_vacancy dv          ON dv.vacancy_bk = ov.vacancy_code AND dv.is_current
JOIN oltp_src.employee oint  ON oint.employee_id = i.interviewer_id
JOIN dim_employee dint       ON dint.employee_bk = oint.email
ON CONFLICT (interview_bk) DO UPDATE
SET interview_date_key=excluded.interview_date_key, candidate_key=excluded.candidate_key,
    vacancy_key=excluded.vacancy_key, interviewer_key=excluded.interviewer_key,
    round_no=excluded.round_no, interview_type=excluded.interview_type,
    score=excluded.score, passed=excluded.passed
WHERE (fact_interview.interview_date_key, fact_interview.candidate_key, fact_interview.vacancy_key,
       fact_interview.interviewer_key, fact_interview.round_no, fact_interview.interview_type,
       fact_interview.score, fact_interview.passed)
   IS DISTINCT FROM
      (excluded.interview_date_key, excluded.candidate_key, excluded.vacancy_key,
       excluded.interviewer_key, excluded.round_no, excluded.interview_type,
       excluded.score, excluded.passed);

INSERT INTO fact_recruitment_daily (date_key, vacancy_key, source_key,
        applications_received, interviews_conducted, offers_extended,
        hires_count, rejections_count, avg_interview_score)
SELECT e.date_key, e.vacancy_key, e.source_key,
       sum(e.is_app)       AS applications_received,
       sum(e.is_intv)      AS interviews_conducted,
       sum(e.is_offer)     AS offers_extended,
       sum(e.is_hire)      AS hires_count,
       sum(e.is_reject)    AS rejections_count,
       round(avg(e.score) FILTER (WHERE e.score IS NOT NULL), 2) AS avg_interview_score
FROM (

    SELECT to_char(a.applied_date,'YYYYMMDD')::int AS date_key,
           dv.vacancy_key, dca.source_key,
           1 is_app, 0 is_intv, 0 is_offer, 0 is_hire, 0 is_reject, NULL::int score
    FROM oltp_src.application a
    JOIN oltp_src.candidate oc ON oc.candidate_id = a.candidate_id
    JOIN dim_candidate dca ON dca.candidate_bk = oc.email
    JOIN oltp_src.vacancy ov ON ov.vacancy_id = a.vacancy_id
    JOIN dim_vacancy dv ON dv.vacancy_bk = ov.vacancy_code AND dv.is_current

    UNION ALL

    SELECT to_char(i.scheduled_at::date,'YYYYMMDD')::int,
           dv.vacancy_key, dca.source_key,
           0, 1, 0, 0, 0, i.score
    FROM oltp_src.interview i
    JOIN oltp_src.application a ON a.application_id = i.application_id
    JOIN oltp_src.candidate oc ON oc.candidate_id = a.candidate_id
    JOIN dim_candidate dca ON dca.candidate_bk = oc.email
    JOIN oltp_src.vacancy ov ON ov.vacancy_id = a.vacancy_id
    JOIN dim_vacancy dv ON dv.vacancy_bk = ov.vacancy_code AND dv.is_current

    UNION ALL

    SELECT to_char(jo.offer_date,'YYYYMMDD')::int,
           dv.vacancy_key, dca.source_key,
           0, 0, 1, 0, 0, NULL
    FROM oltp_src.job_offer jo
    JOIN oltp_src.application a ON a.application_id = jo.application_id
    JOIN oltp_src.candidate oc ON oc.candidate_id = a.candidate_id
    JOIN dim_candidate dca ON dca.candidate_bk = oc.email
    JOIN oltp_src.vacancy ov ON ov.vacancy_id = a.vacancy_id
    JOIN dim_vacancy dv ON dv.vacancy_bk = ov.vacancy_code AND dv.is_current

    UNION ALL

    SELECT to_char(jo.response_date,'YYYYMMDD')::int,
           dv.vacancy_key, dca.source_key,
           0, 0, 0, 1, 0, NULL
    FROM oltp_src.job_offer jo
    JOIN oltp_src.application a ON a.application_id = jo.application_id AND a.status = 'Hired'
    JOIN oltp_src.candidate oc ON oc.candidate_id = a.candidate_id
    JOIN dim_candidate dca ON dca.candidate_bk = oc.email
    JOIN oltp_src.vacancy ov ON ov.vacancy_id = a.vacancy_id
    JOIN dim_vacancy dv ON dv.vacancy_bk = ov.vacancy_code AND dv.is_current
    WHERE jo.response_date IS NOT NULL

    UNION ALL

    SELECT to_char(h.entered_at::date,'YYYYMMDD')::int,
           dv.vacancy_key, dca.source_key,
           0, 0, 0, 0, 1, NULL
    FROM oltp_src.application_stage_history h
    JOIN oltp_src.recruitment_stage rs ON rs.stage_id = h.stage_id AND rs.stage_name = 'Rejected'
    JOIN oltp_src.application a ON a.application_id = h.application_id
    JOIN oltp_src.candidate oc ON oc.candidate_id = a.candidate_id
    JOIN dim_candidate dca ON dca.candidate_bk = oc.email
    JOIN oltp_src.vacancy ov ON ov.vacancy_id = a.vacancy_id
    JOIN dim_vacancy dv ON dv.vacancy_bk = ov.vacancy_code AND dv.is_current
) e
GROUP BY e.date_key, e.vacancy_key, e.source_key
ON CONFLICT (date_key, vacancy_key, source_key) DO UPDATE
SET applications_received=excluded.applications_received,
    interviews_conducted=excluded.interviews_conducted,
    offers_extended=excluded.offers_extended,
    hires_count=excluded.hires_count,
    rejections_count=excluded.rejections_count,
    avg_interview_score=excluded.avg_interview_score
WHERE (fact_recruitment_daily.applications_received, fact_recruitment_daily.interviews_conducted,
       fact_recruitment_daily.offers_extended, fact_recruitment_daily.hires_count,
       fact_recruitment_daily.rejections_count, fact_recruitment_daily.avg_interview_score)
   IS DISTINCT FROM
      (excluded.applications_received, excluded.interviews_conducted,
       excluded.offers_extended, excluded.hires_count,
       excluded.rejections_count, excluded.avg_interview_score);

COMMIT;

SELECT 'dim_date'        AS table_name, count(*) FROM dim_date
UNION ALL SELECT 'dim_country',     count(*) FROM dim_country
UNION ALL SELECT 'dim_location',    count(*) FROM dim_location
UNION ALL SELECT 'dim_department',  count(*) FROM dim_department
UNION ALL SELECT 'dim_position',    count(*) FROM dim_position
UNION ALL SELECT 'dim_source',      count(*) FROM dim_source
UNION ALL SELECT 'dim_stage',       count(*) FROM dim_stage
UNION ALL SELECT 'dim_skill',       count(*) FROM dim_skill
UNION ALL SELECT 'dim_employee',    count(*) FROM dim_employee
UNION ALL SELECT 'dim_candidate',   count(*) FROM dim_candidate
UNION ALL SELECT 'dim_vacancy (all versions)', count(*) FROM dim_vacancy
UNION ALL SELECT 'dim_vacancy (current)',      count(*) FROM dim_vacancy WHERE is_current
UNION ALL SELECT 'bridge_candidate_skill',     count(*) FROM bridge_candidate_skill
UNION ALL SELECT 'fact_application',           count(*) FROM fact_application
UNION ALL SELECT 'fact_interview',             count(*) FROM fact_interview
UNION ALL SELECT 'fact_recruitment_daily',     count(*) FROM fact_recruitment_daily
ORDER BY table_name;
