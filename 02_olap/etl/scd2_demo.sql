\set ON_ERROR_STOP on
SET search_path TO hr_oltp;

UPDATE vacancy
SET status     = 'Filled',
    salary_max = salary_max + 15000,
    closed_date = CURRENT_DATE
WHERE vacancy_code = 'REQ-2025-001';

SELECT vacancy_code, status, salary_min, salary_max, closed_date
FROM vacancy WHERE vacancy_code = 'REQ-2025-001';
