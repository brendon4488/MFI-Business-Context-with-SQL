-- ============================================================
-- MFI PORTFOLIO BUSINESS INTELLIGENCE REPORT — SQL QUERIES
-- ============================================================
-- METRIC DEFINITIONS :
--   PAR30              = SUM(outstanding WHERE >30 days late) / SUM(outstanding, all loans)
--                         balance-weighted, not loan-count-weighted
--   Reduction rate      = (funded_amount - outstanding) / funded_amount
--                         proxy for repayment progress, not schedule-adjusted
--   Default rate        = COUNT(Charged Off) / COUNT(all loans in segment)
--   Loan-to-income      = funded_amount / (avg_monthly_income * 12)
--   Branch identity      = derived by tagging LoanID with source file (branch01 / branch02),
--                         since branch is not a native column on the merged loans table
-- ============================================================


-- ============================================================
-- PORTFOLIO HEALTH — BASICS
-- ============================================================

-- 1. Total outstanding principal across all currently active loans
-- Business use: baseline exposure figure everything else is measured against
SELECT SUM(outstanding) AS Outstanding_Principal
FROM loans 
WHERE loan_status IN ('Current')


-- 2. Principal reduction rate across total scheduled principal
-- Business use: how much of the original funded book has been paid down overall
SELECT ((SUM(funded_amount) - SUM(outstanding)) / SUM(funded_amount)) * 100 AS Reduction_Rate
FROM loans


-- 3. Loan counts by status (fully paid, current, overdue, charged off)
-- Business use: portfolio composition snapshot for management reporting
SELECT loan_status, COUNT(loan_status) AS loan_count
FROM loans
GROUP BY loan_status


-- 4. PAR30 — percentage of outstanding portfolio that is >30 days overdue
-- FIXED: was SUM(loan_status), a text column — cannot SUM text.
-- Balance-weighted per the standard PAR30 definition above.
SELECT SUM(CASE WHEN loan_status = 'Late (31-90 days)' THEN outstanding ELSE 0 END) 
       / SUM(outstanding) * 100 AS PAR30_Ratio
FROM loans


-- 5. PAR30 by branch — see Branch Intelligence section (Q14) for the branch-mapped version.


-- ============================================================
-- PRODUCT PERFORMANCE
-- ============================================================

-- 6. Principal reduction rate by loan product, ranked
-- Business use: identifies which products carry balances longer than expected relative to term
SELECT loan_type, ((SUM(funded_amount) - SUM(outstanding)) / SUM(funded_amount)) * 100 AS Reduction_Rate
FROM loans
GROUP BY loan_type
ORDER BY Reduction_Rate DESC


-- 7. PAR30 and default rate: agricultural vs personal loans
-- Business use: direct comparison of the portfolio's two largest products
SELECT loan_type,
  SUM(CASE WHEN loan_status = 'Late (31-90 days)' THEN outstanding ELSE 0 END) / SUM(outstanding) AS PAR30,
  SUM(CASE WHEN loan_status = 'Charged Off' THEN 1 ELSE 0 END) / COUNT(*) AS default_rate
FROM loans
WHERE loan_type IN ('Agricultural Loan','Personal Loan')
GROUP BY loan_type


-- 8. Default rate by loan purpose
-- Business use: distinguishes risk by *reason for borrowing*, distinct from product type
SELECT purpose, 
  SUM(CASE WHEN loan_status='Charged Off' THEN 1 ELSE 0 END) / COUNT(*) AS default_rate
FROM loans
GROUP BY purpose


-- 9. Default rate by loan-term band
-- Business use: tests whether longer-term loans carry more or less risk than short-term ones
SELECT 
  CASE 
    WHEN term_months BETWEEN 1 AND 6 THEN '1-6 months'
    WHEN term_months BETWEEN 7 AND 12 THEN '7-12 months'
    WHEN term_months BETWEEN 13 AND 24 THEN '13-24 months'
    WHEN term_months >= 25 THEN '25+ months'
  END AS term_band,
  SUM(CASE WHEN loan_status = 'Charged Off' THEN 1 ELSE 0 END) / COUNT(*) * 100 AS percentage_default
FROM loans
GROUP BY term_band
ORDER BY term_band


-- ============================================================
-- BORROWER RISK PROFILING
-- ============================================================

-- 10. PAR30 and default rate by occupation
-- Business use: identifies which income sources correlate with repayment difficulty
SELECT occupation,
  SUM(CASE WHEN loan_status='Late (31-90 days)' THEN outstanding ELSE 0 END) / SUM(outstanding) AS PAR30,
  SUM(CASE WHEN loan_status='Charged Off' THEN 1 ELSE 0 END) / COUNT(*) AS default_rate
FROM loans
GROUP BY occupation
ORDER BY PAR30 DESC, default_rate DESC


-- 11. Reduction rate, PAR30, default rate by home ownership status
-- Business use: tests whether housing stability is a predictor of repayment behavior
SELECT home_ownership,
  (SUM(funded_amount) - SUM(outstanding)) / SUM(funded_amount) AS REDUCTION_RATE,
  SUM(CASE WHEN loan_status = 'Late (31-90 days)' THEN outstanding ELSE 0 END) / SUM(outstanding) AS PAR30,
  SUM(CASE WHEN loan_status = 'Charged Off' THEN 1 ELSE 0 END) / COUNT(*) AS default_rate
FROM loans
GROUP BY home_ownership


-- 12. Reduction rate, PAR30, default rate by income band
-- Business use: tests whether income level predicts repayment performance
-- NOTE: income band cutoffs must match Q13/Q26 exactly — same definition, reused.
SELECT 
  CASE 
    WHEN avg_monthly_income < 2500000 THEN 'LOW'
    WHEN avg_monthly_income < 5000000 THEN 'MEDIUM' 
    WHEN avg_monthly_income < 7500000 THEN 'HIGH' 
    ELSE 'VERY HIGH'
  END AS income_band,
  (SUM(funded_amount) - SUM(outstanding)) / SUM(funded_amount) AS REDUCTION_RATE,
  SUM(CASE WHEN loan_status = 'Late (31-90 days)' THEN outstanding ELSE 0 END) / SUM(outstanding) AS PAR30,
  SUM(CASE WHEN loan_status = 'Charged Off' THEN 1 ELSE 0 END) / COUNT(*) AS default_rate
FROM loans 
JOIN customers ON customers.CustomerID = loans.customer_id
GROUP BY income_band


-- 13. Average loan-to-income ratio by borrower segment (occupation x income band)
-- Business use: flags segments that are over-leveraged relative to income
SELECT l.occupation,
  CASE 
    WHEN avg_monthly_income < 2500000 THEN 'LOW'
    WHEN avg_monthly_income < 5000000 THEN 'MEDIUM' 
    WHEN avg_monthly_income < 7500000 THEN 'HIGH' 
    ELSE 'VERY HIGH'
  END AS income_band,
  AVG(funded_amount / (avg_monthly_income * 12)) AS avg_loan_to_income,
  COUNT(*) AS segment_size
FROM loans l
JOIN customers c ON l.customer_id = c.customer_id
GROUP BY l.occupation, income_band
HAVING COUNT(*) >= 10   -- drop segments too small to be a meaningful average
ORDER BY avg_loan_to_income DESC


-- ============================================================
-- BRANCH INTELLIGENCE
-- ============================================================

-- 14. Branch comparison — reduction rate, PAR30, default rate, outstanding balance
-- Business use: top-line comparison of the two branches' portfolio health
SELECT 
  branch_map.branch,
  (SUM(l.funded_amount) - SUM(l.outstanding)) / SUM(l.funded_amount) AS reduction_rate,
  SUM(CASE WHEN l.loan_status = 'Late (31-90 days)' THEN l.outstanding ELSE 0 END) / SUM(l.outstanding) AS PAR30,
  SUM(CASE WHEN l.loan_status = 'Charged Off' THEN 1 ELSE 0 END) / COUNT(*) AS default_rate,
  SUM(l.outstanding) AS outstanding_balance
FROM loans l
JOIN (
    SELECT loan_id, 'Branch01' AS branch FROM loan_txn_branch01
    UNION ALL
    SELECT loan_id, 'Branch02' AS branch FROM loan_txn_branch02
) AS branch_map ON l.loan_id = branch_map.loan_id
GROUP BY branch_map.branch


-- 15. Borrower composition by branch (occupation, loan type, income band)
-- Business use: establishes whether the two branches serve genuinely different borrower
-- populations — needed context before interpreting Q14's raw comparison
SELECT branch_map.branch, l.occupation, l.loan_type, 
  CASE 
    WHEN avg_monthly_income < 2500000 THEN 'LOW'
    WHEN avg_monthly_income < 5000000 THEN 'MEDIUM' 
    WHEN avg_monthly_income < 7500000 THEN 'HIGH' 
    ELSE 'VERY HIGH'
  END AS income_band,
  COUNT(*) AS loan_count,
  COUNT(*) * 100.0 / SUM(COUNT(*)) OVER (PARTITION BY branch_map.branch) AS pct_of_branch
FROM loans l
JOIN customers c ON l.customer_id = c.customer_id
JOIN (
    SELECT loan_id, 'Branch01' AS branch FROM branch01
    UNION ALL
    SELECT loan_id, 'Branch02' AS branch FROM branch02
) AS branch_map ON l.loan_id = branch_map.loan_id
GROUP BY branch_map.branch, l.occupation, l.loan_type, income_band
ORDER BY branch_map.branch, pct_of_branch DESC


-- 16. Branch comparison controlled for borrower/loan segment
-- Business use: tests whether Q14's raw branch gap survives once occupation, product, and
-- income are held constant — separates a genuine branch effect from a composition effect
-- (same logic as a Simpson's Paradox check)
SELECT 
  l.occupation,
  l.loan_type,
  CASE 
    WHEN c.avg_monthly_income < 2500000 THEN 'LOW'
    WHEN c.avg_monthly_income < 5000000 THEN 'MEDIUM' 
    WHEN c.avg_monthly_income < 7500000 THEN 'HIGH' 
    ELSE 'VERY HIGH'
  END AS income_band,
  SUM(CASE WHEN branch_map.branch = 'Branch01' THEN 1 ELSE 0 END) AS b1_count,
  SUM(CASE WHEN branch_map.branch = 'Branch01' AND l.loan_status = 'Late (31-90 days)' THEN l.outstanding ELSE 0 END) 
    / NULLIF(SUM(CASE WHEN branch_map.branch = 'Branch01' THEN l.outstanding ELSE 0 END), 0) AS b1_par30,
  SUM(CASE WHEN branch_map.branch = 'Branch02' THEN 1 ELSE 0 END) AS b2_count,
  SUM(CASE WHEN branch_map.branch = 'Branch02' AND l.loan_status = 'Late (31-90 days)' THEN l.outstanding ELSE 0 END) 
    / NULLIF(SUM(CASE WHEN branch_map.branch = 'Branch02' THEN l.outstanding ELSE 0 END), 0) AS b2_par30
FROM loans l
JOIN customers c ON l.customer_id = c.customer_id
JOIN (
    SELECT loan_id, 'Branch01' AS branch FROM branch01
    UNION ALL
    SELECT loan_id, 'Branch02' AS branch FROM branch02
) AS branch_map ON l.loan_id = branch_map.loan_id
GROUP BY l.occupation, l.loan_type, income_band
HAVING b1_count >= 10 AND b2_count >= 10   -- drop segments too thin to trust the comparison
ORDER BY ABS(b1_par30 - b2_par30) DESC


-- ============================================================
-- GEOGRAPHIC PATTERNS
-- ============================================================

-- 17. PAR30 by region, ranked
-- FIXED: was loan-count-weighted (numerator counted loans, not balance). Now consistent
-- with the balance-weighted PAR30 definition used everywhere else in this file.
SELECT region, 
  COUNT(*) AS loan_count,
  SUM(CASE WHEN loan_status = 'Late (31-90 days)' THEN outstanding ELSE 0 END) * 100.0 / SUM(outstanding) AS PAR30_PCT
FROM loans
GROUP BY region 
ORDER BY PAR30_PCT DESC  


-- 18. Township-level default rate, flagging above-average townships
-- RESTORED — was missing in this version.
SELECT township, 
  COUNT(*) AS loan_count, 
  SUM(CASE WHEN loan_status='Charged Off' THEN 1 ELSE 0 END) * 100.0 / COUNT(*) AS pct_defaulted
FROM loans
GROUP BY township
HAVING pct_defaulted > (
    SELECT SUM(CASE WHEN loan_status='Charged Off' THEN 1 ELSE 0 END) * 100.0 / COUNT(*)
    FROM loans
)
ORDER BY pct_defaulted DESC


-- 19. Default rate by region, controlled for occupation, income, product, loan size
-- RESTORED — was missing in this version.
-- Business use: same stratified-comparison logic as Q16, applied to geography — tests
-- whether regional risk differences (Q17/Q18) persist once borrower/loan mix is matched.
SELECT 
  region,
  occupation,
  CASE 
    WHEN c.avg_monthly_income < 2500000 THEN 'LOW'
    WHEN c.avg_monthly_income < 5000000 THEN 'MEDIUM' 
    WHEN c.avg_monthly_income < 7500000 THEN 'HIGH' 
    ELSE 'VERY HIGH'
  END AS income_band,
  loan_type,
  CASE
    WHEN funded_amount < 1000000 THEN 'SMALL'
    WHEN funded_amount < 2500000 THEN 'MEDIUM'
    ELSE 'LARGE'
  END AS loan_size_band,
  COUNT(*) AS loan_count,
  SUM(CASE WHEN loan_status='Charged Off' THEN 1 ELSE 0 END) * 100.0 / COUNT(*) AS default_rate
FROM loans l
JOIN customers c ON l.customer_id = c.customer_id
GROUP BY region, occupation, income_band, loan_type, loan_size_band
HAVING COUNT(*) >= 10   -- 5-way grouping on ~2000 rows will thin out fast; check row survival
ORDER BY region, default_rate DESC


-- ============================================================
-- EARLY WARNING SIGNALS
-- ============================================================

-- 20. Grace-period loans, characterized by occupation composition
-- Business use: identifies which occupations are over-represented in grace period relative
-- to their overall portfolio share — an early-warning candidate segment
SELECT 
  occupation,
  SUM(CASE WHEN l.loan_status='In Grace Period' THEN 1 ELSE 0 END) AS grace_count,
  SUM(CASE WHEN l.loan_status='In Grace Period' THEN 1 ELSE 0 END) * 100.0 
    / (SELECT COUNT(*) FROM loans WHERE loan_status='In Grace Period') AS pct_of_grace,
  COUNT(*) * 100.0 / (SELECT COUNT(*) FROM loans) AS pct_of_portfolio
FROM loans l
JOIN customers c ON l.customer_id = c.customer_id
GROUP BY occupation
ORDER BY pct_of_grace DESC


-- 21. Grace-period vs fully-current loans, by occupation composition
-- Business use: narrower comparison than Q20 — benchmarks grace period specifically
-- against the healthiest population (Current), not the whole portfolio
SELECT occupation,
  SUM(CASE WHEN loan_status='In Grace Period' THEN 1 ELSE 0 END) AS grace_count,
  SUM(CASE WHEN loan_status='In Grace Period' THEN 1 ELSE 0 END) * 100.0 
    / SUM(SUM(CASE WHEN loan_status='In Grace Period' THEN 1 ELSE 0 END)) OVER () AS pct_of_grace,
  SUM(CASE WHEN loan_status='Current' THEN 1 ELSE 0 END) AS current_count,
  SUM(CASE WHEN loan_status='Current' THEN 1 ELSE 0 END) * 100.0 
    / SUM(SUM(CASE WHEN loan_status='Current' THEN 1 ELSE 0 END)) OVER () AS pct_of_current
FROM loans
WHERE loan_status IN ('In Grace Period','Current')
GROUP BY occupation
ORDER BY pct_of_grace DESC


-- 22. Concentration of 31-90 day overdue principal by product, region, occupation
-- Business use: pinpoints exactly where overdue exposure is concentrated for collections
-- prioritization
SELECT loan_type, region, occupation, 
  COUNT(*) AS loan_count,
  SUM(CASE WHEN loan_status = 'Late (31-90 days)' THEN outstanding ELSE 0 END) AS outstanding_principal
FROM loans
GROUP BY loan_type, region, occupation
ORDER BY outstanding_principal DESC 


-- 23. Average Days Overdue for charged-off loans (snapshot proxy)
-- CAVEAT: Days Overdue is a point-in-time field, not a historical charge-off-date record.
-- This is a proxy for "days overdue at charge-off," not an audited figure — state this
-- once in the README rather than per-query.
SELECT AVG(days_overdue) AS avg_days_overdue_at_snapshot
FROM loans
WHERE loan_status = 'Charged Off'


-- ============================================================
-- LOAN SIZING & STRUCTURE
-- ============================================================

-- 24. Average original funded loan amount, portfolio-wide
SELECT AVG(funded_amount) AS avg_funded_amount
FROM loans 


-- 25. Average funded loan amount by occupation, region, loan type
-- NOTE: three-way grouping on ~2000 rows will produce thin cells — COUNT(*) added
-- so low-volume averages are visible rather than silently misread as reliable.
SELECT occupation, region, loan_type, 
  COUNT(*) AS loan_count,
  AVG(funded_amount) AS avg_funded_amount
FROM loans 
GROUP BY occupation, region, loan_type
ORDER BY avg_funded_amount DESC 


-- 26. Loan-to-income ratio by borrower segment (occupation x income band)
-- Duplicate of Q13's definition, intentionally kept identical (average-of-ratios, 
-- annualized income) so both sections of the report agree on the same numbers.
SELECT l.occupation,
  CASE
    WHEN c.avg_monthly_income < 2500000 THEN 'LOW'
    WHEN c.avg_monthly_income < 5000000 THEN 'MEDIUM'
    WHEN c.avg_monthly_income < 7500000 THEN 'HIGH'
    ELSE 'VERY HIGH'
  END AS income_band,
  AVG(l.funded_amount / (c.avg_monthly_income * 12)) AS avg_loan_to_income,
  COUNT(*) AS segment_size
FROM loans l
JOIN customers c ON l.customer_id = c.customer_id
GROUP BY l.occupation, income_band
HAVING COUNT(*) >= 10
ORDER BY avg_loan_to_income DESC


-- ============================================================
-- RETENTION & LOYALTY
-- ============================================================

-- 27. Borrowers with two or more loans, and their loan count
-- Business use: base list feeding the repeat-borrower analysis in Q28/Q29
SELECT c.CustomerID, c.Name, COUNT(l.customer_id) AS loan_count
FROM loans l
JOIN customers c ON l.customer_id = c.CustomerID
GROUP BY c.CustomerID, c.Name
HAVING COUNT(l.customer_id) >= 2
ORDER BY loan_count DESC


-- 28. Reduction rate, PAR30, default rate: first-time vs repeat borrowers
-- Business use: tests whether an institution's own repeat-lending decisions correlate
-- with better repayment outcomes
SELECT 
  borrower_type.borrower_type,
  (SUM(l.funded_amount) - SUM(l.outstanding)) / SUM(l.funded_amount) AS reduction_rate,
  SUM(CASE WHEN l.loan_status = 'Late (31-90 days)' THEN l.outstanding ELSE 0 END) / SUM(l.outstanding) AS par30,
  SUM(CASE WHEN l.loan_status = 'Charged Off' THEN 1 ELSE 0 END) / COUNT(*) AS default_rate,
  COUNT(*) AS loan_count
FROM loans l
JOIN (
    SELECT customer_id, 
      CASE WHEN COUNT(*) >= 2 THEN 'Repeat' ELSE 'First Time' END AS borrower_type
    FROM loans
    GROUP BY customer_id
) AS borrower_type ON l.customer_id = borrower_type.customer_id
GROUP BY borrower_type.borrower_type


-- 29. Percentage of repeat borrowers by occupation, ranked
-- Business use: identifies which occupations show the strongest borrower loyalty/retention
SELECT 
  c.occupation,
  COUNT(*) AS total_borrowers,
  SUM(CASE WHEN borrower_type.borrower_type = 'Repeat' THEN 1 ELSE 0 END) AS repeat_borrowers,
  SUM(CASE WHEN borrower_type.borrower_type = 'Repeat' THEN 1 ELSE 0 END) * 100.0 / COUNT(*) AS pct_repeat
FROM (
    SELECT customer_id, 
      CASE WHEN COUNT(*) >= 2 THEN 'Repeat' ELSE 'First Time' END AS borrower_type
    FROM loans
    GROUP BY customer_id
) AS borrower_type
JOIN customers c ON borrower_type.customer_id = c.CustomerID
GROUP BY c.occupation
HAVING total_borrowers >= 10
ORDER BY pct_repeat DESC
