# Project status: Tableau Usage ML

**As of:** 24 Dec 2026 | **Stage:** kit written, not yet run

## Where we are

| Item | Status |
|---|---|
| General ML playbook | Done, saved in `Ch17/ML_Use_Case_Playbook_Any_Dataset.md`; its Python is untested |
| Tableau run guide, SQL, ETL and R | Written, **untested** |
| Benefits and new-technique proposal | Done, `Benefits_Opportunities_and_Exploration.md` |
| MySQL column names | Login and view known; the others need checking |
| PostgreSQL history | **Unknown.** Tableau's default is only 183 days |
| Access and approvals | Not started |
| Real data extracted | No |

## How we got here

1. Reviewed the Chapter 17 hospital project. Linear regression had lower test error than the neural network, so simple models come first here too.
2. Wrote a playbook that works for any dataset.
3. Applied it to the Tableau v1 and v2 notes and built this kit.

## Decisions made

- Read-only sources and a separate research store. The ETL and 4 AM task stay unchanged.
- Python does the ETL. R does the models.
- The unit is one person on one site.
- Inactive means no normal login and no view for 30 days.
- Dormant accounts use rules, not ML.
- The inactivity model is used only if it beats the rule.
- People make every licence and security decision.

## The six use cases

| Use case | Ready to try on real data? | Method |
|---|---|---|
| Dormant licences | Yes | Rule: 90 days without use |
| Unusual activity | Yes, after approval | Isolation Forest, optional autoencoder |
| Future inactivity | Pilot only until about late April 2027, or longer history | Rule, logistic, LightGBM |
| Usage forecast | Short range only | Simple methods compared |
| User segments | Yes | k-means |
| Similar dashboards | Yes | Shared-viewer similarity, Item2Vec later |
| Job failure | No | Needs column names |

Dormant licences is the rule-based first part of use case 1.

## Next actions

| # | Action | Owner |
|---|---|---|
| 1 | Run the fake-data test, Step 4 | Project lead |
| 2 | Run MySQL inventory, Step 1 | Project lead |
| 3 | Check PostgreSQL date range, Step 2 | Project lead, Tableau admin |
| 4 | Request read-only access and both approvals | Project lead, DBA, Privacy |
| 5 | Fix column names or errors from 1 to 3 | Claude |
| 6 | Extract real data and review the dormant list | Project lead, licence owner |

## Open questions

1. Is PostgreSQL the Tableau Server repository or a separate archive?
2. How far back does it go?
3. Why did logins per user double in November?
4. Which machine will run this?
5. Who reviews licences, and who reviews security alerts?

## To continue in a new chat

Attach this file and `Tableau_ML_Run_and_Capture_Steps.md`, then paste:

```text
Continue the Tableau Usage ML project. Read both files first.
I have finished step ___. Here is the output or error: ___
Keep the source systems read-only and do not change the existing ETL.
```
