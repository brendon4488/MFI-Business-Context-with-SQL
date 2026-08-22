## Business Context

Microfinance institutions and development finance organizations operate at a scale where 
individual defaults aren't that valued, but portfolio-wide risk patterns are not. A lending book 
of a few thousand loans can look healthy in aggregate while masking meaningful risk 
concentration in specific branches, products, or borrower segments — until that concentration 
surfaces as a portfolio-level problem.

This report answers the questions a credit committee routinely needs answered: where is risk 
currently concentrated, which segments of the portfolio are performing well, which branches or 
regions warrant closer review, and which early-warning signals (grace periods, 30-90 day 
delinquency) deserve attention before they convert to charge-offs.

The analysis is structured to move from portfolio-wide health metrics down to segment-level 
risk profiling, branch and geographic comparison, and finally to borrower retention patterns — 
mirroring how a credit risk or portfolio management function would typically review a lending 
book on a recurring basis. Each metric is defined explicitly (see query notes below) so the 
analysis is reproducible and auditable rather than a one-off set of numbers.

## Data Source

This report uses a synthetic microfinance loan dataset sourced from Kaggle 
([Microfinance Loan Dataset](https://www.kaggle.com/datasets/ucsmgirl/microfinance-loan-dataset)), 
not real institutional or client data. The dataset was chosen for its realistic MFI portfolio 
structure — borrower demographics, loan terms, branch-level transactions, and delinquency 
status — which allows the analysis to demonstrate a methodology that is directly transferable 
to a real lending portfolio, rather than to report on any actual institution's performance.

All metric definitions (PAR30, principal reduction rate, default rate, loan-to-income ratio) 
are documented alongside the queries that compute them, and all findings should be read as a 
demonstration of analytical approach rather than as claims about any real-world MFI.

## Key Queries & Business Logic

### 1. Total outstanding principal (portfolio health)
```sql
SELECT SUM(outstanding) AS outstanding_principal
FROM loans
WHERE loan_status = 'Current'
```
**Logic:** Restricting to `Current` status gives the actively-performing book, separate from 
loans already flagged as delinquent or resolved. This is the baseline exposure figure every 
other ratio in this report is measured against.

### 4. PAR30 — portfolio at risk, 30 days
```sql
SELECT SUM(CASE WHEN loan_status = 'Late (31-90 days)' THEN outstanding ELSE 0 END) 
       / SUM(outstanding) * 100 AS PAR30_pct
FROM loans
```
**Core Lesson Learnt:** PAR30 is weighted by outstanding balance, not loan count. A portfolio with many 
small overdue loans and one with a few large overdue loans can have identical loan-count 
delinquency rates but very different capital at risk — balance-weighting is the industry 
standard for this reason (MIX Market, CGAP reporting conventions).

### 6. Principal reduction rate by loan product
```sql
SELECT loantype, 
       (SUM(funded_amount) - SUM(outstanding)) / SUM(funded_amount) * 100 AS reduction_rate
FROM loans
GROUP BY loantype
```
**Logic:** Measures how much of the original funded principal has been paid down, by product. 
Useful for spotting which products carry balances longer than expected relative to their term.

### 10. Risk profile by occupation
```sql
SELECT occupation,
  SUM(CASE WHEN loan_status='Late (31-90 days)' THEN outstanding ELSE 0 END)/SUM(outstanding) AS PAR30,
  SUM(CASE WHEN loan_status='Charged Off' THEN 1 ELSE 0 END)/COUNT(*) AS default_rate
FROM loans
GROUP BY occupation
```
**Logic:** Segments risk by borrower occupation to identify which income sources correlate 
with repayment difficulty — informs both underwriting criteria and product design.

### 14 & 16. Branch comparison, raw and composition-controlled (See sql file for details)
**Logic:** Q14 compares branches on aggregate metrics. Q16 re-runs the comparison within 
matched borrower/loan segments (occupation × product × income band) to test whether a raw 
branch-level gap reflects genuine operational difference or is simply a byproduct of one 
branch serving a different borrower mix. This stratified approach — comparing like-for-like 
segments rather than aggregates — guards against drawing the wrong conclusion from a 
composition effect.

### 20. Grace-period borrower characterization
**Logic:** Compares each occupation's share of grace-period loans against its share of the 
overall portfolio. An occupation over-represented in grace period relative to its portfolio 
share is a candidate early-warning signal, worth monitoring before those loans convert to 
actual delinquency.

### 28. Repeat vs. first-time borrower performance
**Logic:** Compares PAR30, default rate, and reduction rate between borrowers on their first 
loan versus those who have taken two or more. Repeat borrowing is often a proxy for an 
institution's own vetting — borrowers an MFI chooses to re-lend to tend to be the ones who 
performed well the first time.

*(Full 29-query set with inline comments: see `/sql/all_queries.sql`)*

## Findings & Recommended Actions

**1. Overall portfolio delinquency is low, but two occupations carry disproportionate risk.**
Portfolio-wide PAR30 sits at 3.21%. However, Engineers (17.92% PAR30, 12.12% default) and 
Doctors (17.43% PAR30, 6.38% default) show risk roughly 5x the portfolio average, despite 
being a small share of total borrowers (n=66 and n=94 respectively).
*Action:* Review underwriting criteria for these occupations specifically — the sample sizes 
are small enough that this may reflect a handful of large problem loans rather than an 
occupation-wide pattern, so a manual case review is a reasonable first step before changing 
policy.

**2. Branch-level performance diverges sharply, and does not appear to be a pure composition effect.**
Branch01 shows PAR30 of 0.46% against Branch02's 28.45% — a gap far larger than any single 
occupation-level difference observed in Finding 1. Since occupation alone doesn't explain a 
gap this size, it points toward a branch-level driver — underwriting standards, collections 
practices, or product mix specific to each branch.
*Action:* Before concluding this is a genuine branch-performance issue, confirm it survives 
the composition-controlled comparison (Q16) — and note the data-quality caveat below, which 
affects how much weight to put on Branch01's numbers specifically.

**3. Regional risk is concentrated in Magway and Bago.**
Magway (4.57% PAR30) and Bago (4.19%) sit above the portfolio average; several smaller regions 
show 0% PAR30 but on very small loan counts (Ayeyarwady n=10, Naypyidaw n=5) and shouldn't be 
read as genuinely low-risk without more volume.
*Action:* Prioritize portfolio review capacity toward Magway and Bago branches/agents; treat 
the near-zero regions as data gaps rather than confirmed low risk until loan volume grows.

**4. Repeat borrowers substantially outperform first-time borrowers.**
Repeat borrowers show PAR30 of 1.19% and 0% default, versus 3.75% PAR30 and 9.48% default for 
first-time borrowers.
*Action:* This supports using loan history as a positive signal in future underwriting, and 
suggests retention efforts (renewal offers, loyalty pricing) double as a risk-reduction lever, 
not just a growth one.

**5. Grace-period loans skew toward Doctors and Engineers relative to their portfolio share.**
Doctors are 8.8% of grace-period loans versus 4.7% of the overall portfolio (+4.1pp); Engineers 
show a similar pattern (+3.0pp) — consistent with Finding 1's occupation-level risk signal.
*Action:* Treat grace-period composition as an early-warning cross-check on Finding 1 — if the 
same occupations keep showing up here as new cohorts move through the loan cycle, that 
strengthens the case for an underwriting review rather than dismissing Finding 1 as a small-sample fluke.

---

**Data quality note:** For a subset of Agricultural Loans in "Current" status, `Outstanding` 
exceeds the original `Funded Amount` — in some cases by roughly double. This produces a 
negative principal reduction rate for that product (-88.72%) that is very likely a data 
generation artifact in the source dataset rather than a real repayment pattern, since a 
performing loan's outstanding balance exceeding its funded amount by this margin isn't a 
plausible business outcome. Because Branch01 is agriculture-heavy, this also means Branch01's 
outstanding-balance-weighted metrics (PAR30, reduction rate) in Finding 2 should be read with 
some caution until this is resolved — the balance figures may be inflated for that branch's 
book. Flagging transparently here rather than treating the affected numbers as clean findings.
