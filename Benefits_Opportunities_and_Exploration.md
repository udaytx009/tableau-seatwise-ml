# Tableau Usage: Benefits, Opportunities and Exploration

**Date:** 24 Dec 2026 | **Status:** proposal, nothing deployed

**Numbers:** usage, licence and job counts in this document are sample figures. Savings are calculated from them.

## 1. Summary

- **Biggest benefit:** reclaiming unused licences. It needs simple rules, not ML. Creators alone could save about $140,000 to $420,000 a year (Section 9).
- **Next:** fewer unneeded refreshes and job failures. Permissions and forecasting are good to have (Section 10).
- **Examples:** Section 11 shows each use case from data to benefit.
- **Evidence so far:** 2,340 users had login events between late August and mid-December. Only 1,265 did in November, so 1,075 had none that month.
- **Best new technique to test:** a "buy-till-you-die" model (BG/BB). It estimates who has stopped using Tableau and can be piloted on the current short history.
- **Best improvement to security alerts:** record reviewer verdicts from day one, then train on them.
- **Decision needed:** approve a dormant-licence review, name a licence owner, and confirm the renewal date.

---

## 2. Current standing

| Area | Today | Gap |
|---|---|---|
| Data | About 4 months in MySQL: 271K logins, 69K views, 227K data source events, 214K permission changes | Short history |
| Longer history | PostgreSQL proposed as 2–3 years | Not confirmed. A Tableau Server repository keeps 183 days by default |
| Code | SQL, ETL and R kit written | Not yet run |
| Access and approvals | Not started | Read-only logins, privacy and security sign-off |
| Ownership | Not assigned | Licence owner and security reviewer |
| Baseline | Dormancy rule defined | Not yet measured |

**Unexplained signal:** logins per user went from about 48 in October to 92 in November, while the number of users fell. Explain this before training any model.

---

## 3. Benefits

### 3.1 Licence savings

Prices below are 2026 US list prices for the Standard edition, as reported by third-party pricing guides: Creator $75, Explorer $42 and Viewer $15 per user per month. **Use your contract prices for any real business case.**

| Licences confirmed unused | If Viewer | If Explorer | If Creator |
|---|---|---|---|
| 100 | $18,000 a year | $50,400 a year | $90,000 a year |
| 300 | $54,000 a year | $151,200 a year | $270,000 a year |
| 500 | $90,000 a year | $252,000 a year | $450,000 a year |

| Downgrade per user | Saving per year |
|---|---|
| Creator to Explorer | $396 |
| Creator to Viewer | $720 |
| Explorer to Viewer | $324 |

**For the 1,080-Creator estimate and decision rules, see Section 9.**

These are illustrations, not forecasts. We don't yet know your full licence mix or how many inactive accounts can really be removed. Contracts are annual, so savings normally arrive at renewal.

### 3.2 Other benefits

| Benefit | Who gains | How to prove it |
|---|---|---|
| Earlier sight of unusual access | Security | Share of alerts worth reviewing |
| Clear record of permission changes | Governance, audit | Bulk changes reviewed within a set time |
| Better licence fit | Licence owner | Downgrades that are not reversed |
| Fewer stale dashboards | Report owners | Failures caught before users report them |
| Easier content discovery | Report users | Clicks on suggested dashboards |

---

## 4. Opportunities, ranked

Scores run from 1 (low) to 5 (high) and are my judgement, for discussion.

| Rank | Opportunity | Value | Ready now | Needs ML? |
|---|---|---|---|---|
| 1 | Reclaim dormant licences | 5 | 5 | No |
| 2 | Downgrade over-licensed users | 4 | 4 | No, rules first |
| 3 | Flag risky permission and token activity | 4 | 3 | Rules, then ML |
| 4 | Predict and reduce job failures | 3 | 3 | Rules, then ML |
| 5 | Spot sudden shifts in usage | 3 | 4 | Statistics |
| 6 | Predict future inactivity | 3 | 2 | Yes |
| 7 | Recommend dashboards | 2 | 3 | Light ML |
| 8 | Forecast usage | 2 | 2 | Only if it drives a decision |

**Three opportunities not in the v2 plan**

1. **Capacity-based Viewer Blocks.** Tableau reportedly introduced these in July 2026 as an alternative to named Viewer licences. They may suit many occasional viewers. Ask your account team for a quote.
2. **Re-engage before reclaiming.** A short email may bring useful users back. Test it on a random half to learn whether it works.
3. **Retire unused dashboards.** The same view data shows content nobody opens, which can also cut refresh load.

---

## 5. New techniques worth testing

### 5.1 Overview

| Use | In the kit now | Proposed challenger | Why it may be better | Priority |
|---|---|---|---|---|
| Inactivity | Rule, logistic, LightGBM | **BG/BB** (buy-till-you-die) | Built for users who leave without telling you; works with less history | **High** |
| Anomalies | Isolation Forest | **Rule pack + peer groups** | Catches known risks and explains itself | **High** |
| Anomalies, later | Optional autoencoder | **Learning from reviewer verdicts** | A few labels can beat label-free models | **High** |
| Usage shifts | Graphs | **Change-point detection (PELT)** | Dates the shift, such as November | **High** |
| Job failures | Not built | **Repeat-failure rule, then LightGBM** | The outcome is already recorded | Medium |
| Recommendations | Shared-viewer similarity | **EASE** | Simple, CPU-friendly, strong published results | Medium |
| Forecast | 4-week average, smoothing | **Chronos-2** | Pretrained, so it needs little history | Medium |
| Small-data prediction | LightGBM | **TabICL or TabPFN-2** | Pretrained for tables, little tuning | Low |
| Segments | k-means | **Hidden Markov model** | Shows users moving between active, occasional and dormant | Low |

"May be better" means worth a fair test. None has been tried on your data.

### 5.2 BG/BB: the one to try first

**Idea:** each week a user either uses Tableau or doesn't. The model separates "uses it rarely" from "has probably stopped".

| User | Pattern | Simple rule says | BG/BB is likely to say |
|---|---|---|---|
| A | Every week for 12 weeks, then 4 weeks of silence | Inactive 4 weeks | Probably stopped |
| B | Once a month all year, 4 weeks of silence | Inactive 4 weeks | Probably still a user |

**Why it fits**
- It needs only three numbers per user: weeks active, last active week and weeks observed.
- It does not need separate 30-day-gap training labels, so a pilot can start earlier.
- The R package `BTYD` supports it, and the kit's `user_day.csv` already holds the input.

**Limits:** it assumes a user who stops never returns, and that habits stay steady. Holidays and quarterly users break those assumptions, so keep the human review.

**Test:** fit on the first 11 full weeks from 7 Sep, then check the next 4. Compare it with days since last use.

### 5.3 Better anomaly detection in three layers

1. **Rules for known risks:** first-ever token login, `delete_all_permissions`, bulk permission changes, or a long-dormant account waking up.
2. **Two comparisons:** the user against their own past, and against peers with the same role.
3. **Learning:** once reviewers have labelled a useful number of alerts, train a model to rank new ones.

**Evidence:** the ADBench study tested 30 methods on 57 datasets. No label-free method was statistically better than the rest. With only 1% of anomalies labelled, most semi-supervised methods beat the best label-free one. **So reviewer verdicts are likely worth more than adding the autoencoder.**

### 5.4 Change-point detection

PELT finds the date when a series shifts to a new level. Run it on logins per user, token logins and active users, by site. It can also warn when a migration or logging gap would mislead the other models. R package: `changepoint`.

### 5.5 EASE for dashboard suggestions

EASE learns which dashboards are viewed by the same people, using one direct calculation. Its paper reports better ranking than several deep models on most public datasets tested. Try it before Item2Vec, because view data is thin at about 69K events.

**Always filter suggestions by the user's access rights.** A dashboard title alone can reveal sensitive information.

### 5.6 Pretrained models

| Model | Good for | Licence position | Verdict |
|---|---|---|---|
| Chronos-2 | Forecasting | Apache 2.0, runs on CPU | Test |
| TabICL | Table prediction | Reported as permissive | Test |
| TabPFN-2 | Up to 10,000 rows | Commercial use with attribution | Test |
| TabPFN-2.5 to 3.5 | Larger tables | **Non-commercial weights** | Avoid without a paid licence |
| TabPFN-4 | Very large tables | Reported as API only until 2027 | Avoid: data would leave your network |
| TimesFM 3.0 | Forecasting | **Non-commercial weights** | Avoid; version 2.5 is Apache 2.0 |

Have legal confirm any licence before use. These models change quickly.

### 5.7 Useful add-ons

- **Randomized re-engagement test:** shows whether an email *causes* people to return.
- **Conformal prediction:** adds honest uncertainty ranges. It needs care when behaviour drifts over time.
- **AI-written alert summaries:** turn an alert into plain English. Use only an approved model and pseudonymised data. It must not decide anything.

### 5.8 Not worth it yet

| Technique | Why not |
|---|---|
| LSTM or Transformer per user | Too little history, hard to explain |
| Graph neural network | High effort. Try simple permission counts first |
| Temporal Fusion Transformer | Needs more history than you have |
| Automatic account or licence removal | A wrong decision harms users. Keep people in control |

---

## 6. Exploration plan

| Order | Experiment | Compare with | Continue if | Stop if |
|---|---|---|---|---|
| 1 | Dormant list, 50-account review | None | 70%+ confirmed reclaimable | Under 40% |
| 2 | Change points on logins | Known events | It explains November | Dates match nothing real |
| 3 | Rule pack + Isolation Forest, 4 weeks | Rules alone | 30%+ of flags worth reviewing | Under 15% |
| 4 | BG/BB, 11 weeks then 4 | Days since last use | Higher precision in the top 100 | No clear gain |
| 5 | Job failure rule | Current process | It catches failures earlier | No one acts on it |
| 6 | EASE | Shared-viewer similarity | Better hit rate on later views | No gain |
| 7 | Chronos-2 | 4-week average | 10%+ lower error | Less than 10% |

Results between the continue and stop levels need another review round.

**Rules for every experiment**
1. Set the pass mark before looking at results.
2. Test on later dates only.
3. Compare against the simple method on the same data.
4. Keep the simple method unless the gain is clear.
5. Record failures too.

---

## 7. Risks

| Risk | Response |
|---|---|
| No one acts on the lists | Name an owner before building more |
| Staff feel monitored | Separate approvals, clear purpose, restricted access |
| A needed licence is removed | Notify first, allow same-day restore |
| History is too short | Rules and BG/BB first; keep collecting |
| Too many models to maintain | Run no more than two experiments at once |

---

## 8. Decisions requested

1. Approve a read-only dormant-licence review.
2. Name a licence owner and a security reviewer.
3. Provide the renewal date, licence counts and contract prices.
4. Confirm where the PostgreSQL history comes from and how far back it goes.
5. Approve experiments 1 and 2 now. Decide on the rest after those results.

---

## 9. Licence savings made simple

This section explains what can be saved, who can move to a cheaper licence, and how to decide fairly.

### 9.1 The short version

- We have about 1,080 Creator licences. They are paid for whether or not they are used.
- At list price that is about **$972,000 a year**.
- Creators are usually added for development work, but the licence often stays after the work ends.
- Giving each person the cheapest licence that covers their real work could save about **$140,000 to $420,000 a year**.

### 9.2 What could be saved

| Change, per Creator | Saving per year |
|---|---|
| Remove the licence | $900 |
| Move to Viewer | $720 |
| Move to Explorer or Explorer (can publish) | $396 |

| Scenario | Remove | Move to Explorer | Per year | Over 3 years |
|---|---|---|---|---|
| Low (10% + 10%) | 108 | 108 | $139,968 | $419,904 |
| Middle (20% + 20%) | 216 | 216 | $279,936 | $839,808 |
| High (30% + 30%) | 324 | 324 | $419,904 | $1,259,712 |

The number of people in each scenario is an assumption until usage is measured. Prices are list prices, and the three-year figures assume the licences stay reduced.

### 9.3 When it is a real saving

**Taking a licence away from someone saves nothing by itself.** It becomes a spare licence that is still paid for. The money is saved only when we:

1. renew with fewer licences,
2. use spare licences instead of buying more, or
3. renew some licences at a cheaper tier.

```text
Real saving = (old quantity x old price) - (new quantity x new price)
```

Check the new unit price, because a smaller order may lose a volume discount.

### 9.4 Which licence does a person need?

Look at the last 180 days. Start at the top and stop at the first "yes".

| # | Question | Licence or role |
|---|---|---|
| 1 | Did they use Desktop or Prep, connect to new data, or create or maintain a data source or flow? | **Creator** |
| 2 | Did they edit, save or publish dashboards in the browser? | **Explorer (can publish)** |
| 3 | Did they explore or edit in the browser without saving to the site? | **Explorer** |
| 4 | Did they only view, filter, comment or subscribe? | **Viewer** |
| 5 | Was there no activity at all? | **Remove (Unlicensed)** |

If the answer is lower than their current licence, they are a **candidate** for a change. It is not yet a decision.

### 9.5 The middle option: Explorer (can publish)

This role uses an Explorer licence, so publishing rights do not cost extra. It suits people who maintain or adjust existing dashboards.

| Can they... | Creator | Explorer (can publish) |
|---|---|---|
| Edit dashboards in the browser | Yes | Yes |
| Save and publish | Yes | Yes, with project permission |
| Build from data already published to Tableau | Yes | Yes |
| Connect to new data or create data sources | Yes | **No** |
| Have a licence for Desktop and Prep | Yes | **No** |

**Working model:** a small group of Creators publishes approved data sources, and others build from them as Explorer (can publish).

**Watch out:** the licence follows the highest role a person holds on the server. If they remain a Creator on one site, there may be no saving.

### 9.6 When to hold a change

Do not change the licence yet if the person:

- received it less than 90 days ago,
- is on leave or does seasonal work,
- owns live content that nobody else maintains,
- is an administrator or a service account,
- needs a higher role on another site, or
- has unknown Desktop or Prep use. **Unknown does not mean unused.**

### 9.7 How the decision is made

1. **Rules** find candidates and show the evidence.
2. **The user and manager** get 14 days to object with a current work need.
3. **A valid objection** keeps the licence, with another review in 90 days.
4. **The licence owner** makes the final decision, including when nobody replies.
5. **Access is restored quickly** if the change was wrong.

Development comes in bursts, so timing matters for Creators:

| Last Creator-only work | Action |
|---|---|
| Within 90 days | Keep |
| 90 to 180 days ago | Ask the user or manager |
| More than 180 days ago | Recommend a cheaper licence |

These limits are suggestions to agree with the licence owner.

### 9.8 Examples

| Person | Last 180 days | Result |
|---|---|---|
| Creator A | Built two data sources | Keep Creator |
| Creator B | Edited dashboards in the browser; confirmed no Desktop or Prep use | Explorer (can publish) |
| Creator C | Viewed dashboards every week | Viewer |
| Creator D | No activity, but owns a live data source | Hold and transfer ownership first |
| Explorer E | Only viewed | Viewer |
| Viewer F | No activity | Remove |

### 9.9 Techniques, from simple to advanced

| Stage | Technique | What it answers |
|---|---|---|
| 1. Now | Rules from 9.4 | Which licence fits their recent work? |
| 2. Next | BG/BB on Creator-only work | Has this person probably stopped developing? |
| 3. Later | Logistic regression, then LightGBM | How likely are they to need Creator in the next 90 days? |
| 4. Alongside | Small pilot group | Do people cope well with the cheaper licence? |

ML helps with borderline cases. It does not make the decision. Keep the rules if a model does not clearly beat them.

### 9.10 Stop the waste from returning

- Give every new Creator licence a **project, manager and end date**.
- At the end date, the manager renews it or it returns to a shared pool.
- Check the pool before buying more.
- Review all Creators every quarter.

### 9.11 What is still missing

| Needed | Why |
|---|---|
| Desktop and Prep last-use dates | Our logs do not show them, so active developers could look inactive |
| Publishing and data source creation events | Shows real development work |
| Date each licence was assigned | Protects new Creators |
| 180 days of history | We have about four months, so the first list is only for asking people |
| Licences bought and licences assigned | Bought but unassigned licences are the easiest saving |
| Contract price, renewal date and reduction terms | Decides the real saving |

The current kit measures logins and views. It cannot make the Creator decision until this data is added.

### 9.12 What to do first

1. Get the contract facts and the Desktop and Prep data. Check Tableau Admin Insights first.
2. List Creators with no Creator-only work, using the rules in 9.4.
3. Take anyone who meets a hold condition in 9.6 off the list. They keep their licence for now.
4. Pilot Explorer (can publish) with 20 to 30 volunteers for one month.
5. If few ask to go back, extend it before renewal.

---

## 10. Savings beyond licences

Licences are the main saving. These areas add to it, but the figures are **worked examples based on assumptions**, not measured results.

### 10.1 Areas with a figure

| Area | How it helps | Type of benefit | Example per year |
|---|---|---|---|
| Stop unneeded refreshes | Less database compute | Cash, **only if the database is billed by usage** | $6,900 to $34,500 |
| Fewer job failures | Less time finding and fixing problems | Staff time | $31,200 |

**How the refresh figure is worked out**

```text
About 1,900 jobs a day                = about 690,000 a year
20% not needed (assumed)              = 138,000 jobs
$0.05 to $0.25 compute each (assumed) = $6,900 to $34,500 a year
```

Not every job is a refresh, so the real figure could be lower. On a fixed-cost database, the gain is speed and capacity, not cash.

**How the job failure figure is worked out**

```text
10 staff hours saved a week (assumed) x $60 an hour (assumed) x 52 weeks = $31,200 a year
```

This frees up time. It cuts a bill only if support spending also falls.

### 10.2 Good to have

| Area | Benefit | Why there is no figure |
|---|---|---|
| Permission and token checks | Earlier warning of mistakes or misuse, better audit evidence | It lowers risk. The cost of an avoided incident cannot be proven |
| Usage forecasting | Better planning for capacity and renewals | It has value only when it changes a decision, and history is short |
| Dashboard recommendations | Easier to find content | Convenience, not a direct saving |
| User segments | Supports licence decisions | Already counted under licences |

### 10.3 Benefits in one view

| Line | Example per year | Confidence today |
|---|---|---|
| **Cash:** Creator licences | $139,968 to $419,904 | Medium. Needs real usage and contract terms |
| **Cash:** fewer refreshes | $6,900 to $34,500 | Low. Depends on database billing |
| **Time:** fewer job failures | $31,200 | Low. Needs actual support hours |
| **Risk and planning:** permissions, forecasting | Not priced | Good to have |

Keep these lines separate. Adding cash, time and risk into one total makes the case easy to challenge.

---

## 11. Overall summary with examples

### 11.1 What we do, in one line

We take Tableau activity logs, find waste or problems with rules and models, give a person a short list, and measure what changed.

```text
Logs --> clean dataset --> rule or model --> short review list --> person decides --> benefit measured
```

### 11.2 Summary by use case

| Use case | Dataset | Method | What improves | Benefit |
|---|---|---|---|---|
| Creator licences | Logins, views, roles, plus Desktop, Prep and publishing data (**still needed**) | Rules, then BG/BB, then LightGBM | Unused or oversized licences | Cash |
| Unneeded refreshes | `background_job` and `access_view` | Rule: refreshed often, not viewed in 90 days | Wasted compute | Cash if billed by usage |
| Job failures | `background_job`, about 262K rows | Repeat-failure rule, then LightGBM | Stale dashboards, manual fixing | Staff time |
| Permissions and tokens | `permissions_change`, about 214K rows, and `login` | Rules, then Isolation Forest | Mistakes and misuse seen late | Lower risk |
| Forecasting | Weekly views and logins | 4-week average, then Chronos-2 | Surprise growth | Better planning |

### 11.3 Worked examples

These stories are invented to show how each use case would work. Money figures use the prices and assumptions above.

**Example 1: A Creator who stopped building**

| | |
|---|---|
| **Situation** | Priya built six dashboards in spring. For seven months she has only viewed them |
| **Dataset** | One row per Creator per week: Creator-only work, views and logins |
| **Method** | Rule: no Creator-only work in 180 days. Later, BG/BB learns from past weeks and estimates whether she has stopped building |
| **Training and test** | Learn from earlier weeks, then check against later weeks the model has not seen |
| **Action** | Her manager confirms, and she moves to Viewer |
| **Issue avoided** | Paying for a development licence used only for viewing |
| **Benefit** | $720 a year. For 100 similar people, $72,000 a year at renewal |

**Example 2: A refresh nobody needs**

| | |
|---|---|
| **Situation** | A sales dashboard refreshes every hour, but no one has opened it for 90 days |
| **Dataset** | Refresh jobs matched to views of the same content |
| **Method** | Rule only. No model training is needed |
| **Action** | The owner agrees to pause the refresh |
| **Issue avoided** | About 8,760 unneeded refreshes a year |
| **Benefit** | $438 to $2,190 a year at $0.05 to $0.25 each, if billed by usage |

**Example 3: A job that keeps failing**

| | |
|---|---|
| **Situation** | A finance refresh fails most Mondays, and users report it first |
| **Dataset** | One row per job run: type, start time, duration, past failures, and result |
| **Method** | Rule: three failures in 30 days. Later, LightGBM predicts the chance that the next run fails |
| **Training and test** | Train on older runs, test on the newest. Compare with the simple rule |
| **Action** | The owner is alerted before Monday and fixes the cause |
| **Issue avoided** | A stale report and repeated manual checking |
| **Benefit** | If it takes 2 hours each week to fix, about $6,240 of staff time a year |

**Example 4: An unusual burst of permission changes (good to have)**

| | |
|---|---|
| **Situation** | An account that rarely changes permissions makes 400 changes in ten minutes |
| **Dataset** | One row per user per day: permission changes, token logins, unusual hours, and the user's own normal level |
| **Method** | Rule for bulk changes. Isolation Forest learns from earlier days and scores new ones |
| **Training and test** | No labels at first. Reviewers mark alerts as useful or not, and those marks train the next version |
| **Action** | A reviewer checks whether it was planned |
| **Issue avoided** | A mistake or misuse left unnoticed |
| **Benefit** | Lower risk and a clear audit record. No money figure claimed |

**Example 5: Planning for growth (good to have)**

| | |
|---|---|
| **Situation** | Usage is rising before renewal, and the team must decide how many licences to buy |
| **Dataset** | Weekly active users and views |
| **Method** | 4-week average as the baseline, compared with Chronos-2, which is pretrained |
| **Training and test** | Forecast several past periods and compare with what really happened |
| **Action** | Use the range, not one number, in renewal planning |
| **Issue avoided** | Buying too many licences or running short |
| **Benefit** | A better decision. Any saving is already counted under licences |

### 11.4 How we prove the benefit

| Use case | Before | After |
|---|---|---|
| Licences | Licences and price in the current contract | Licences and price at renewal |
| Refreshes | Jobs run and compute cost per month | The same measures after changes |
| Job failures | Failures and hours spent per month | The same measures after fixes |
| Permissions | Time until a bulk change is noticed | The same measure, plus share of useful alerts |
| Forecasting | Error of the 4-week average | Error of the new model |

### 11.5 The bottom line

1. **Licences are the main financial benefit** and need rules first.
2. **Refreshes and job failures are the next step**, because the outcome data already exists.
3. **Permissions and forecasting are good to have**, valued for safety and planning.
4. **Models are added only when they beat the simple rule**, and people make the final decision.

**Status:** nothing here has been run on real data yet. The refresh and job failure work also needs the `background_job` column names, and it is not in the current kit.

---

## Sources

**Internal:** project planning notes. Counts shown here are sample figures, and November inactivity and logins per user are calculated from them. Login events include token logins and logouts, and some users may have left.

**External, checked 24 Dec 2026**
- Retention: [Tableau Help](https://help.tableau.com/current/server/en-us/adminview_postgres.htm)
- Pricing: [Numlytics](https://numlytics.com/blog/tableau-pricing-explained/), [Redress Compliance](https://redresscompliance.com/tableau-pricing-2026-creator-explorer-viewer). [AgentSQL](https://agentsql.com/tableau-pricing) reports that Tableau no longer publishes every role price
- Licence and role rules: [Permissions, Site Roles, and Licenses](https://help.tableau.com/current/online/en-us/permission_license_siterole.htm), [Tableau site capabilities](https://help.tableau.com/current/pro/desktop/en-us/web_author_overview.htm), [Permissions](https://help.tableau.com/current/online/en-us/permissions.htm)
- Viewer Blocks: [Toollers](https://toollers.com/pricing/tableau-pricing/)
- BG/BB in R: [BTYD package](https://cran.r-project.org/web/packages/BTYD/refman/BTYD.html)
- Anomaly benchmark: [ADBench](https://arxiv.org/abs/2206.09426)
- EASE: [Steck, 2019](https://arxiv.org/abs/1905.03375)
- Forecasting: [Chronos](https://github.com/amazon-science/chronos-forecasting), [model comparison](https://www.datacamp.com/blog/best-time-series-foundation-models), [TimesFM licences](https://hivebook.wiki/wiki/timesfm-google-s-decoder-only-time-series-foundation-model)
- Table models: [TabPFN licences](https://github.com/PriorLabs/tabpfn), [overview including TabICL](https://www.datacamp.com/blog/what-are-tabular-foundation-models), [TabPFN-4](https://letsdatascience.com/blog/tabpfn-4-reads-10-million-rows-cant-download-until-2027)
