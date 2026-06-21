SET search_path TO hr_oltp;

WITH reached AS (
    SELECT s.stage_order, s.stage_name, count(DISTINCT h.application_id) AS applications
    FROM application_stage_history h
    JOIN recruitment_stage s ON s.stage_id = h.stage_id
    GROUP BY s.stage_order, s.stage_name
)
SELECT stage_order, stage_name, applications,
       round(100.0 * applications /
             NULLIF(max(applications) OVER (), 0), 1) AS pct_of_applied
FROM reached
ORDER BY stage_order;

SELECT d.department_name,
       src.source_name,
       count(*)                                  AS hires,
       round(avg(o.response_date - a.applied_date), 1) AS avg_days_to_hire
FROM application a
JOIN job_offer  o   ON o.application_id = a.application_id AND o.status = 'Accepted'
JOIN candidate  c   ON c.candidate_id = a.candidate_id
JOIN application_source src ON src.source_id = c.source_id
JOIN vacancy    v   ON v.vacancy_id = a.vacancy_id
JOIN position   p   ON p.position_id = v.position_id
JOIN department d   ON d.department_id = p.department_id
WHERE a.status = 'Hired'
GROUP BY d.department_name, src.source_name
ORDER BY avg_days_to_hire;

SELECT src.source_name,
       count(DISTINCT c.candidate_id)                          AS candidates,
       count(a.application_id)                                 AS applications,
       count(o.offer_id)                                       AS offers,
       count(*) FILTER (WHERE a.status = 'Hired')              AS hires,
       round(100.0 * count(*) FILTER (WHERE a.status = 'Hired')
             / NULLIF(count(a.application_id), 0), 1)          AS hire_rate_pct
FROM application_source src
JOIN candidate   c ON c.source_id = src.source_id
LEFT JOIN application a ON a.candidate_id = c.candidate_id
LEFT JOIN job_offer  o ON o.application_id = a.application_id
GROUP BY src.source_name
ORDER BY hires DESC, applications DESC;

SELECT v.vacancy_code,
       p.title || ' (' || p.seniority_level || ')' AS role,
       v.status,
       COALESCE(v.closed_date, CURRENT_DATE) - v.opened_date AS days_open,
       count(DISTINCT a.application_id)             AS applications,
       count(i.interview_id)                        AS interviews
FROM vacancy v
JOIN position p ON p.position_id = v.position_id
LEFT JOIN application a ON a.vacancy_id = v.vacancy_id
LEFT JOIN interview   i ON i.application_id = a.application_id
GROUP BY v.vacancy_code, role, v.status, days_open
ORDER BY days_open DESC, applications ASC;

SELECT sk.skill_name, sk.skill_category,
       count(DISTINCT cs.candidate_id) AS candidates_with_skill,
       count(DISTINCT vs.vacancy_id) FILTER (WHERE vs.is_required) AS vacancies_requiring
FROM skill sk
LEFT JOIN candidate_skill cs ON cs.skill_id = sk.skill_id
LEFT JOIN vacancy_skill   vs ON vs.skill_id = sk.skill_id
GROUP BY sk.skill_name, sk.skill_category
ORDER BY vacancies_requiring DESC, candidates_with_skill DESC;
