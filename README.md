# +EV Sports Betting Engine 🎯

A production-ready SQL Server database schema for tracking sportsbook odds, calculating expected value (EV), and identifying positive expected value (+EV) betting opportunities across multiple sportsbooks.

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![SQL Server](https://img.shields.io/badge/SQL%20Server-2016%2B-red.svg)](https://www.microsoft.com/en-us/sql-server)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)](http://makeapullrequest.com)

## 📋 Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Quick Start](#quick-start)
- [Database Schema](#database-schema)
- [Usage Examples](#usage-examples)
- [Editions Comparison](#editions-comparison)
- [How +EV Betting Works](#how-ev-betting-works)
- [Sample Queries](#sample-queries)
- [Contributing](#contributing)
- [License](#license)
- [Contact](#contact)

## 🎲 Overview

This free, open-source edition provides the complete SQL foundation for building a sports betting expected value calculator. The engine:

- Tracks odds from multiple sportsbooks
- Calculates fair probability using median implied probability
- Identifies positive expected value opportunities
- Supports multiple sports (NBA, NFL, MLB, etc.)
- Handles moneyline, spread, and totals markets

Perfect for data analysts, sports bettors, or anyone looking to understand the math behind professional sports betting.

## ✨ Features

### 🏗️ Complete Database Schema
- **6 core tables** with proper relationships and constraints
- Foreign key constraints for data integrity
- Performance-optimized indexes
- Check constraints to ensure valid data

### 🧮 Automated Calculations
- Convert American odds to implied probability
- Convert American odds to decimal odds
- Calculate expected value using median fair probability methodology
- Automatic edge detection (flags +EV opportunities)

### 📊 Production-Ready Views
- **`vw_plus_ev_opportunities`** - Clean, queryable view of all +EV bets
- Pre-filtered for scheduled, upcoming games only
- All relevant bet information in one place
- Calculated profit projections

### 🎲 Sample Data Included
- 8 realistic US sportsbooks (DraftKings, FanDuel, BetMGM, etc.)
- 15 teams across NBA and NFL
- 7 scheduled games with realistic timing
- 30+ odds entries with intentional +EV opportunities for testing

### 🛠️ Utility Procedures
- `sp_calculate_expected_value` - Recalculate EV for all odds
- `sp_refresh_ev_calculations` - Refresh calculations on demand
- `sp_cleanup_old_games` - Remove old completed games
- `vw_betting_summary` - High-level statistics dashboard

## 🚀 Quick Start

### Prerequisites
- SQL Server 2016 or later
- SQL Server Management Studio (SSMS) or Azure Data Studio

### Installation

1. **Clone the repository**
```bash
git clone https://github.com/acsqlworks/ev-betting-engine.git
cd ev-betting-engine
```

2. **Create the database**
```sql
CREATE DATABASE EvEngine_Free;
GO
```

3. **Run the setup script**
```sql
-- Open ev_betting_engine.sql in SSMS and execute
-- This will create all tables, functions, procedures, and sample data
```

4. **Verify installation**
```sql
-- Check summary statistics
SELECT * FROM vw_betting_summary;

-- View top +EV opportunities
SELECT TOP 10 * FROM vw_plus_ev_opportunities
ORDER BY expected_value DESC;
```

## 📐 Database Schema

### Core Tables

```
sportsbooks
├── id (PK)
├── name
├── url
├── region
└── is_active

teams
├── id (PK)
├── name
├── league
├── abbreviation
└── city

games
├── id (PK)
├── home_team_id (FK → teams)
├── away_team_id (FK → teams)
├── game_datetime
├── league
└── status

markets
├── id (PK)
├── game_id (FK → games)
├── market_type (moneyline, spread, total)
├── selection (home, away, over, under)
└── line_value

odds
├── id (PK)
├── market_id (FK → markets)
├── sportsbook_id (FK → sportsbooks)
├── odds_american
├── odds_decimal
├── implied_probability
└── last_updated

expected_value_results
├── id (PK)
├── odds_id (FK → odds)
├── fair_probability
├── expected_value
├── edge_percentage
└── edge_flag
```

## 📖 Usage Examples

### Find All +EV Opportunities

```sql
SELECT 
    game_datetime,
    league,
    home_team + ' vs ' + away_team AS matchup,
    bet_description,
    sportsbook,
    odds_american,
    CAST(edge_percentage AS DECIMAL(5,2)) AS edge_pct,
    CAST(profit_on_100 AS DECIMAL(10,2)) AS profit_on_100
FROM vw_plus_ev_opportunities
WHERE expected_value > 0
ORDER BY expected_value DESC;
```

### Best Opportunities by League

```sql
SELECT 
    league,
    COUNT(*) AS num_opportunities,
    AVG(edge_percentage) AS avg_edge_pct,
    MAX(edge_percentage) AS max_edge_pct
FROM vw_plus_ev_opportunities
WHERE expected_value > 0
GROUP BY league
ORDER BY avg_edge_pct DESC;
```

### Add Your Own Odds Data

```sql
-- Insert a new game
INSERT INTO games (home_team_id, away_team_id, game_datetime, league, status)
VALUES (1, 2, '2025-12-15 19:00:00', 'NBA', 'scheduled');

-- Create markets for the game
INSERT INTO markets (game_id, market_type, selection, line_value)
VALUES 
    (SCOPE_IDENTITY(), 'moneyline', 'home', NULL),
    (SCOPE_IDENTITY(), 'moneyline', 'away', NULL);

-- Add odds from different sportsbooks
INSERT INTO odds (market_id, sportsbook_id, odds_american, odds_decimal, implied_probability)
VALUES 
    (1, 1, -150, dbo.fn_american_to_decimal(-150), dbo.fn_calculate_implied_probability(-150)),
    (1, 2, -145, dbo.fn_american_to_decimal(-145), dbo.fn_calculate_implied_probability(-145));

-- Recalculate expected value
EXEC sp_calculate_expected_value;
```

## 🎁 Editions Comparison

### 🆓 Free GitHub Edition (This Repository)
✅ Complete SQL schema  
✅ PostgreSQL-compatible views  
✅ Basic EV calculation engine  
✅ Sample data with real scenarios  
✅ Demo queries and examples  
✅ Full documentation  

**Perfect for:** Learning, testing, building custom solutions

---

### 💎 Paid Discord Edition
Everything in Free, plus:  
✅ Real-time odds updates  
✅ Steam move detection  
✅ Instant +EV alerts  
✅ Prop betting lines  
✅ Closing Line Value (CLV) tracking  
✅ Kelly Criterion stake recommendations  
✅ Discord bot integration  
✅ Premium support community  

**Perfect for:** Active bettors who need real-time data

---

### 🚀 Paid Standalone Edition
Everything in Discord, plus:  
✅ Web dashboard interface  
✅ CSV export functionality  
✅ Custom alert rules  
✅ Historical analysis  
✅ Advanced filtering  
✅ API access  

**Perfect for:** Professional bettors and developers

[**Learn more about paid editions →**](mailto:acsqlworks@gmail.com)

## 🧠 How +EV Betting Works

**Expected Value (EV)** is the average amount you can expect to win or lose per bet over the long run.

### The Math

```
EV = (Fair Probability × Decimal Odds) - 1
```

**Positive EV (+EV)** means the bet has value because the odds offered are better than the true probability suggests.

### Example

Suppose the fair probability of a team winning is **55%** (0.55):

| Sportsbook | Odds | Decimal | Implied Prob | EV | Edge % |
|------------|------|---------|--------------|-----|--------|
| Book A | -110 | 1.909 | 52.4% | +0.05 | **+5.0%** ✅ |
| Book B | -125 | 1.800 | 55.6% | -0.01 | -1.0% ❌ |

**Book A offers +EV** because their implied probability (52.4%) is lower than the fair probability (55%), creating an edge.

### How This Engine Finds +EV

1. **Collects odds** from multiple sportsbooks for each market
2. **Calculates implied probability** from each book's odds
3. **Determines fair probability** using the median of all implied probabilities
4. **Calculates EV** for each odds entry against the fair probability
5. **Flags opportunities** where EV > 0

## 📝 Sample Queries

### Top 20 +EV Opportunities
```sql
SELECT TOP 20
    game_datetime,
    league,
    home_team + ' vs ' + away_team AS matchup,
    bet_description,
    sportsbook,
    odds_american,
    CAST(edge_percentage AS DECIMAL(5,2)) AS edge_pct
FROM vw_plus_ev_opportunities
WHERE expected_value > 0
ORDER BY expected_value DESC;
```

### Best Sportsbooks for +EV
```sql
SELECT 
    sportsbook,
    COUNT(*) AS num_opportunities,
    AVG(edge_percentage) AS avg_edge_pct
FROM vw_plus_ev_opportunities
WHERE expected_value > 0
GROUP BY sportsbook
ORDER BY num_opportunities DESC;
```

### Upcoming Games with Most +EV Opportunities
```sql
SELECT 
    game_datetime,
    home_team + ' vs ' + away_team AS matchup,
    league,
    COUNT(*) AS num_plus_ev_bets,
    MAX(edge_percentage) AS best_edge
FROM vw_plus_ev_opportunities
WHERE expected_value > 0
GROUP BY game_datetime, home_team, away_team, league
ORDER BY num_plus_ev_bets DESC;
```

## 🤝 Contributing

Contributions are welcome! Here's how you can help:

1. **Fork the repository**
2. **Create a feature branch** (`git checkout -b feature/amazing-feature`)
3. **Commit your changes** (`git commit -m 'Add amazing feature'`)
4. **Push to the branch** (`git push origin feature/amazing-feature`)
5. **Open a Pull Request**

### Ideas for Contributions
- Add support for more sports leagues
- Implement PostgreSQL version
- Create Python/R analysis scripts
- Add more market types (player props, parlays, etc.)
- Improve EV calculation methodology
- Add unit tests
- Write tutorials or blog posts

## 📄 License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## 📧 Contact

**GitHub:** [@acsqlworks](https://github.com/acsqlworks)  
**Email:** acsqlworks@gmail.com

---

### ⚠️ Disclaimer

This software is for educational and research purposes only. Sports betting involves risk, and you should never bet more than you can afford to lose. This tool does not guarantee profits. Always gamble responsibly and check your local laws regarding sports betting.

Past performance does not guarantee future results. Expected value calculations are based on theoretical mathematics and may not reflect actual outcomes.

---

### 🌟 Show Your Support

If you find this project helpful, please consider:
- ⭐ Starring the repository
- 🐛 Reporting bugs or issues
- 💡 Suggesting new features
- 📢 Sharing with others who might benefit

**Built with ❤️ by sports betting enthusiasts, for sports betting enthusiasts.**
