SET search_path TO hr_olap;

SELECT ds.stage_order, ds.stage_name,
       sum(fa.application_count) AS applications,
       round(100.0 * sum(fa.application_count)
             / NULLIF(sum(sum(fa.application_count)) OVER (), 0), 1) AS pct_of_total
FROM fact_application fa
JOIN dim_stage ds ON ds.stage_key = fa.final_stage_key
GROUP BY ds.stage_order, ds.stage_name
ORDER BY ds.stage_order;

SELECT dd.department_name,
       dsrc.source_name,
       sum(fa.is_hired)                          AS hires,
       round(avg(fa.time_to_hire_days), 1)       AS avg_days_to_hire
FROM fact_application fa
JOIN dim_vacancy   dv  ON dv.vacancy_key = fa.vacancy_key
JOIN dim_position  dp  ON dp.position_key = dv.position_key
JOIN dim_department dd ON dd.department_key = dp.department_key
JOIN dim_source    dsrc ON dsrc.source_key = fa.source_key
WHERE fa.is_hired = 1
GROUP BY dd.department_name, dsrc.source_name
ORDER BY avg_days_to_hire;

SELECT dsrc.source_name,
       sum(fa.application_count) AS applications,
       sum(fa.is_offer)          AS offers,
       sum(fa.is_hired)          AS hires,
       round(100.0 * sum(fa.is_hired)
             / NULLIF(sum(fa.application_count), 0), 1) AS hire_rate_pct
FROM fact_application fa
JOIN dim_source dsrc ON dsrc.source_key = fa.source_key
GROUP BY dsrc.source_name
ORDER BY hires DESC, applications DESC;

SELECT dt.year, dt.month, dt.month_name,
       sum(frd.applications_received) AS applications,
       sum(frd.interviews_conducted)  AS interviews,
       sum(frd.offers_extended)       AS offers,
       sum(frd.hires_count)           AS hires,
       round(avg(frd.avg_interview_score) FILTER (WHERE frd.avg_interview_score IS NOT NULL), 2)
                                      AS avg_interview_score
FROM fact_recruitment_daily frd
JOIN dim_date dt ON dt.date_key = frd.date_key
GROUP BY dt.year, dt.month, dt.month_name
ORDER BY dt.year, dt.month;

SELECT dsk.skill_name, dsk.skill_category,
       count(DISTINCT bcs.candidate_key)                       AS candidates_with_skill,
       round(avg(bcs.years_experience), 1)                     AS avg_years_experience
FROM dim_skill dsk
LEFT JOIN bridge_candidate_skill bcs ON bcs.skill_key = dsk.skill_key
GROUP BY dsk.skill_name, dsk.skill_category
ORDER BY candidates_with_skill DESC;
