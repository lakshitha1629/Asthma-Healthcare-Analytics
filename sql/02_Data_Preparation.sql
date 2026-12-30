-- 02 Data preparation | Lakshitha Perera

-- 2.1 Correct data types
DROP VIEW IF EXISTS vw_patient_typed;

CREATE VIEW vw_patient_typed AS
WITH typed_data AS (
    SELECT
        TRIM(Patient_ID) AS patient_id,
        NULLIF(UPPER(TRIM(Gender)), '') AS gender_code,
        CAST(Year_of_Birth AS INTEGER) AS birth_year,
        DATE(bp_date1) AS bp_date1,
        DATE(bp_date2) AS bp_date2,
        CAST(NULLIF(TRIM(sys_val1), '') AS REAL) AS sys_val1,
        CAST(NULLIF(TRIM(sys_val2), '') AS REAL) AS sys_val2,
        DATE(chltot_date1) AS chltot_date1,
        DATE(chltot_date2) AS chltot_date2,
        DATE(mwaydist_date1) AS mwaydist_date1,
        CAST(NULLIF(TRIM(mwaydist_km1), '') AS REAL) AS mwaydist_km1,
        NULLIF(TRIM(smok_code1), '') AS smok_code1,
        NULLIF(TRIM(fh_asthma_code1), '') AS fh_asthma_code1,
        NULLIF(TRIM(diab_code1), '') AS diab_code1,
        NULLIF(TRIM(cvdrx_code1), '') AS cvdrx_code1,
        CAST(asthma_worsened AS INTEGER) AS asthma_worsened
    FROM patients_raw
)
SELECT * FROM typed_data;

-- 2.2 Translate codes
-- Assumption: cigarette, cigar and pipe codes mean Smoker.
DROP VIEW IF EXISTS vw_patient_categorical;

CREATE VIEW vw_patient_categorical AS
WITH categorical_data AS (
    SELECT
        p.*,
        CASE
            WHEN gender_code IN ('M', '446151000124109') THEN 'Male'
            WHEN gender_code IN ('F', '446141000124107') THEN 'Female'
            ELSE 'Unknown'
        END AS gender,
        CASE
            WHEN smok_code1 IS NULL THEN 'Not recorded'
            WHEN smok_code1 IN ('266919005', '8392000') THEN 'Non-smoker'
            WHEN smok_code1 IN ('266920004', '230056004', '230057008', '230058003')
                THEN 'Smoker'
            ELSE 'Invalid code'
        END AS smoking_status,
        CASE WHEN fh_asthma_code1 IS NULL THEN 0 ELSE 1 END AS family_history_flag,
        CASE WHEN diab_code1 IS NULL THEN 0 ELSE 1 END AS diabetes_flag,
        CASE WHEN cvdrx_code1 IS NULL THEN 0 ELSE 1 END AS cvd_flag
    FROM vw_patient_typed p
)
SELECT * FROM categorical_data;

-- 2.3 Check the groups
SELECT gender, COUNT(*) AS patients
FROM vw_patient_categorical
GROUP BY gender;

SELECT smoking_status, COUNT(*) AS patients
FROM vw_patient_categorical
GROUP BY smoking_status;

-- 2.4 Remove impossible values
-- Readings dated before birth become NULL. No patient is deleted.
DROP VIEW IF EXISTS vw_patient_cleaned;

CREATE VIEW vw_patient_cleaned AS
WITH cleaned_data AS (
    SELECT
        p.*,
        CASE WHEN CAST(strftime('%Y', bp_date1) AS INTEGER) >= birth_year
             THEN bp_date1 END AS bp_date1_clean,
        CASE WHEN CAST(strftime('%Y', bp_date2) AS INTEGER) >= birth_year
             THEN bp_date2 END AS bp_date2_clean,
        CASE WHEN CAST(strftime('%Y', bp_date1) AS INTEGER) >= birth_year
              AND sys_val1 >= 60 AND sys_val1 <= 260
             THEN sys_val1 END AS sys_val1_clean,
        CASE WHEN CAST(strftime('%Y', bp_date2) AS INTEGER) >= birth_year
              AND sys_val2 >= 60 AND sys_val2 <= 260
             THEN sys_val2 END AS sys_val2_clean,
        CASE WHEN CAST(strftime('%Y', mwaydist_date1) AS INTEGER) >= birth_year
              AND mwaydist_km1 >= 0
             THEN mwaydist_km1 END AS distance_km
    FROM vw_patient_categorical p
)
SELECT * FROM cleaned_data;

-- 2.5 Check before and after cleaning
SELECT
    COUNT(*) AS patients,
    COUNT(sys_val1) AS bp1_before,
    COUNT(sys_val1_clean) AS bp1_after,
    COUNT(sys_val2) AS bp2_before,
    COUNT(sys_val2_clean) AS bp2_after,
    COUNT(mwaydist_km1) AS distance_before,
    COUNT(distance_km) AS distance_after
FROM vw_patient_cleaned;

-- 2.6 Create features
-- Data extracted on 2026-01-21, so 12 months starts on 2025-01-21.
DROP VIEW IF EXISTS vw_patient_features;

CREATE VIEW vw_patient_features AS
WITH feature_data AS (
    SELECT
        p.*,
        2026 - birth_year AS age,
        CASE
            WHEN distance_km IS NULL THEN 'Unknown'
            WHEN distance_km < 1 THEN 'Under 1 km'
            WHEN distance_km < 5 THEN '1 to 5 km'
            WHEN distance_km < 10 THEN '5 to 10 km'
            ELSE '10 km or more'
        END AS distance_band,
        (COALESCE(sys_val1_clean, sys_val2_clean)
         + COALESCE(sys_val2_clean, sys_val1_clean)) / 2.0 AS systolic_mean,
        CASE WHEN bp_date1_clean > '2025-01-21' THEN 1 ELSE 0 END
        + CASE WHEN bp_date2_clean > '2025-01-21' THEN 1 ELSE 0 END
        + CASE WHEN chltot_date1 > '2025-01-21' THEN 1 ELSE 0 END
        + CASE WHEN chltot_date2 > '2025-01-21' THEN 1 ELSE 0 END AS checks_last_12m
    FROM vw_patient_cleaned p
)
SELECT * FROM feature_data;

-- 2.7 Check the distance bands
SELECT
    distance_band,
    COUNT(*) AS patients,
    ROUND(100.0 * AVG(asthma_worsened), 1) AS worsened_pct
FROM vw_patient_features
GROUP BY distance_band;

-- 2.8 Final view for MATLAB
DROP VIEW IF EXISTS vw_asthma_model;

CREATE VIEW vw_asthma_model AS
SELECT
    patient_id, age, gender, smoking_status, family_history_flag,
    distance_km, distance_band, systolic_mean, diabetes_flag, cvd_flag,
    checks_last_12m, asthma_worsened
FROM vw_patient_features;

-- 2.9 Final check
SELECT
    COUNT(*) AS records,
    COUNT(DISTINCT patient_id) AS unique_patients,
    SUM(asthma_worsened) AS worsened,
    COUNT(*) - COUNT(distance_km) AS missing_distance,
    COUNT(*) - COUNT(systolic_mean) AS missing_systolic
FROM vw_asthma_model;

-- 2.10 Export as model_data.csv
SELECT * FROM vw_asthma_model ORDER BY patient_id;
