-- 01 Data understanding | Lakshitha Perera
-- Input: patients_raw, imported from input/asthma_records.csv

-- 1.1 Table structure
PRAGMA table_info(patients_raw);

-- 1.2 First 10 patients
SELECT * FROM patients_raw LIMIT 10;

-- 1.3 Records and unique patients
SELECT
    COUNT(*) AS total_records,
    COUNT(DISTINCT Patient_ID) AS unique_patients
FROM patients_raw;

-- 1.4 Missing values
SELECT
    COUNT(*) - COUNT(NULLIF(TRIM(Gender), '')) AS gender,
    COUNT(*) - COUNT(NULLIF(TRIM(smok_code1), '')) AS smoking,
    COUNT(*) - COUNT(NULLIF(TRIM(fh_asthma_code1), '')) AS family_history,
    COUNT(*) - COUNT(NULLIF(TRIM(mwaydist_km1), '')) AS distance,
    COUNT(*) - COUNT(NULLIF(TRIM(sys_val1), '')) AS systolic,
    COUNT(*) - COUNT(NULLIF(TRIM(chltot_val1), '')) AS total_cholesterol,
    COUNT(*) - COUNT(NULLIF(TRIM(chlhdl_val1), '')) AS hdl
FROM patients_raw;

-- 1.5 Codes and worsening rate
-- 160357008 means family history of hypertension, not asthma.
WITH codes AS (
    SELECT 'Gender' AS variable, Gender AS code, asthma_worsened FROM patients_raw
    UNION ALL
    SELECT 'Smoking', smok_code1, asthma_worsened FROM patients_raw
    UNION ALL
    SELECT 'Family history', fh_asthma_code1, asthma_worsened FROM patients_raw
)
SELECT
    variable,
    COALESCE(NULLIF(TRIM(code), ''), 'Missing') AS recorded_code,
    COUNT(*) AS patients,
    ROUND(100.0 * AVG(CAST(asthma_worsened AS INTEGER)), 1) AS worsened_pct
FROM codes
GROUP BY variable, recorded_code
ORDER BY variable, patients DESC;

-- 1.6 Number ranges
WITH numbers AS (
    SELECT 'Year of birth' AS variable, Year_of_Birth AS value FROM patients_raw
    UNION ALL
    SELECT 'Systolic BP 1', sys_val1 FROM patients_raw
    UNION ALL
    SELECT 'Systolic BP 2', sys_val2 FROM patients_raw
    UNION ALL
    SELECT 'Distance km', mwaydist_km1 FROM patients_raw
    UNION ALL
    SELECT 'HDL 2', chlhdl_val2 FROM patients_raw
)
SELECT
    variable,
    COUNT(*) AS recorded,
    MIN(CAST(value AS REAL)) AS minimum,
    MAX(CAST(value AS REAL)) AS maximum,
    ROUND(AVG(CAST(value AS REAL)), 2) AS mean,
    SUM(CASE WHEN CAST(value AS REAL) <= 0 THEN 1 ELSE 0 END) AS zero_or_negative
FROM numbers
WHERE NULLIF(TRIM(value), '') IS NOT NULL
GROUP BY variable;

-- 1.7 Distance outliers (IQR rule)
WITH ranked AS (
    SELECT
        CAST(mwaydist_km1 AS REAL) AS km,
        ROW_NUMBER() OVER (ORDER BY CAST(mwaydist_km1 AS REAL)) AS row_num,
        COUNT(*) OVER () AS total
    FROM patients_raw
    WHERE NULLIF(TRIM(mwaydist_km1), '') IS NOT NULL
),
quartiles AS (
    SELECT
        MAX(CASE WHEN row_num = (total + 3) / 4 THEN km END) AS Q1,
        MAX(CASE WHEN row_num = (3 * total + 3) / 4 THEN km END) AS Q3
    FROM ranked
)
SELECT
    Q1,
    Q3,
    ROUND(Q3 + 1.5 * (Q3 - Q1), 2) AS upper_limit,
    (SELECT COUNT(*) FROM ranked WHERE km > Q3 + 1.5 * (Q3 - Q1)) AS outliers
FROM quartiles;

-- 1.8 Dates before birth and invalid dates
WITH dates AS (
    SELECT 'BP 1' AS variable, bp_date1 AS event_date, Year_of_Birth FROM patients_raw
    UNION ALL
    SELECT 'BP 2', bp_date2, Year_of_Birth FROM patients_raw
    UNION ALL
    SELECT 'Distance', mwaydist_date1, Year_of_Birth FROM patients_raw
    UNION ALL
    SELECT 'Cholesterol 1', chltot_date1, Year_of_Birth FROM patients_raw
    UNION ALL
    SELECT 'Cholesterol 2', chltot_date2, Year_of_Birth FROM patients_raw
)
SELECT
    variable,
    SUM(CASE WHEN CAST(strftime('%Y', event_date) AS INTEGER)
                  < CAST(Year_of_Birth AS INTEGER) THEN 1 ELSE 0 END) AS before_birth,
    SUM(CASE WHEN DATE(event_date) IS NULL THEN 1 ELSE 0 END) AS invalid_dates
FROM dates
WHERE NULLIF(TRIM(event_date), '') IS NOT NULL
GROUP BY variable;

-- 1.9 Target
SELECT
    asthma_worsened,
    COUNT(*) AS patients,
    ROUND(100.0 * COUNT(*) / (SELECT COUNT(*) FROM patients_raw), 2) AS percentage
FROM patients_raw
GROUP BY asthma_worsened;

-- 1.10 Records by age group
SELECT
    CASE WHEN 2026 - CAST(Year_of_Birth AS INTEGER) < 20
         THEN 'Under 20' ELSE '20 and over' END AS age_group,
    COUNT(*) AS patients,
    COUNT(NULLIF(TRIM(smok_code1), '')) AS smoking_records,
    COUNT(NULLIF(TRIM(fh_asthma_code1), '')) AS family_history_records
FROM patients_raw
GROUP BY age_group;
