-- =====================================================
-- +EV SPORTS BETTING ENGINE - SQL SERVER EDITION
-- Free Edition - GitHub Ready
-- =====================================================
-- This schema tracks odds from multiple sportsbooks,
-- calculates expected value, and identifies +EV opportunities
-- =====================================================

USE EvEngine_Free
GO

-- =====================================================
-- 1. SPORTSBOOKS TABLE
-- Stores information about different sportsbooks
-- =====================================================
CREATE TABLE sportsbooks (
    id INT IDENTITY(1,1) PRIMARY KEY,
    name NVARCHAR(100) NOT NULL,
    url NVARCHAR(255),
    region NVARCHAR(50), -- US, UK, etc.
    is_active BIT DEFAULT 1,
    created_at DATETIME2 DEFAULT GETDATE()
);

-- Index for quick lookups by name
CREATE INDEX idx_sportsbooks_name ON sportsbooks(name);

-- =====================================================
-- 2. TEAMS TABLE
-- Stores team information across different leagues
-- =====================================================
CREATE TABLE teams (
    id INT IDENTITY(1,1) PRIMARY KEY,
    name NVARCHAR(100) NOT NULL,
    league NVARCHAR(50) NOT NULL, -- NBA, NFL, MLB, etc.
    abbreviation NVARCHAR(10),
    city NVARCHAR(100),
    created_at DATETIME2 DEFAULT GETDATE()
);

-- Index for quick lookups by league
CREATE INDEX idx_teams_league ON teams(league);

-- =====================================================
-- 3. GAMES TABLE
-- Stores scheduled games between teams
-- =====================================================
CREATE TABLE games (
    id INT IDENTITY(1,1) PRIMARY KEY,
    home_team_id INT NOT NULL,
    away_team_id INT NOT NULL,
    game_datetime DATETIME2 NOT NULL,
    league NVARCHAR(50) NOT NULL,
    status NVARCHAR(20) DEFAULT 'scheduled', -- scheduled, live, completed, cancelled
    created_at DATETIME2 DEFAULT GETDATE(),
    CONSTRAINT fk_games_home_team FOREIGN KEY (home_team_id) REFERENCES teams(id),
    CONSTRAINT fk_games_away_team FOREIGN KEY (away_team_id) REFERENCES teams(id),
    CONSTRAINT chk_different_teams CHECK (home_team_id != away_team_id)
);

-- Indexes for performance
CREATE INDEX idx_games_datetime ON games(game_datetime);
CREATE INDEX idx_games_league ON games(league);
CREATE INDEX idx_games_status ON games(status);

-- =====================================================
-- 4. MARKETS TABLE
-- Stores different betting markets for each game
-- =====================================================
CREATE TABLE markets (
    id INT IDENTITY(1,1) PRIMARY KEY,
    game_id INT NOT NULL,
    market_type NVARCHAR(50) NOT NULL, -- moneyline, spread, total
    selection NVARCHAR(50) NOT NULL, -- home, away, over, under
    line_value DECIMAL(10,2) NULL, -- NULL for moneyline, value for spread/total
    created_at DATETIME2 DEFAULT GETDATE(),
    CONSTRAINT fk_markets_game FOREIGN KEY (game_id) REFERENCES games(id),
    CONSTRAINT chk_market_type CHECK (market_type IN ('moneyline', 'spread', 'total')),
    CONSTRAINT chk_selection CHECK (selection IN ('home', 'away', 'over', 'under'))
);

-- Composite index for quick market lookups
CREATE INDEX idx_markets_game_type ON markets(game_id, market_type);

-- =====================================================
-- 5. ODDS TABLE
-- Stores odds from different sportsbooks for each market
-- =====================================================
CREATE TABLE odds (
    id INT IDENTITY(1,1) PRIMARY KEY,
    market_id INT NOT NULL,
    sportsbook_id INT NOT NULL,
    odds_american INT NOT NULL, -- e.g., -110, +150
    odds_decimal DECIMAL(10,4) NOT NULL, -- e.g., 1.91, 2.50
    implied_probability DECIMAL(10,6) NOT NULL, -- calculated from American odds
    last_updated DATETIME2 DEFAULT GETDATE(),
    CONSTRAINT fk_odds_market FOREIGN KEY (market_id) REFERENCES markets(id),
    CONSTRAINT fk_odds_sportsbook FOREIGN KEY (sportsbook_id) REFERENCES sportsbooks(id)
);

-- Indexes for performance
CREATE INDEX idx_odds_market ON odds(market_id);
CREATE INDEX idx_odds_sportsbook ON odds(sportsbook_id);
CREATE INDEX idx_odds_last_updated ON odds(last_updated);

-- =====================================================
-- 6. EXPECTED VALUE RESULTS TABLE
-- Stores calculated EV for each odds entry
-- =====================================================
CREATE TABLE expected_value_results (
    id INT IDENTITY(1,1) PRIMARY KEY,
    odds_id INT NOT NULL,
    fair_probability DECIMAL(10,6) NOT NULL, -- median implied prob across all books
    expected_value DECIMAL(10,6) NOT NULL, -- calculated EV
    edge_percentage DECIMAL(10,4) NOT NULL, -- EV as percentage
    edge_flag BIT NOT NULL, -- TRUE if EV > 0
    calculated_at DATETIME2 DEFAULT GETDATE(),
    CONSTRAINT fk_ev_odds FOREIGN KEY (odds_id) REFERENCES odds(id)
);

-- Index for quick +EV lookups
CREATE INDEX idx_ev_edge_flag ON expected_value_results(edge_flag, expected_value DESC);

GO

-- =====================================================
-- FUNCTION: Calculate Implied Probability from American Odds
-- =====================================================
CREATE FUNCTION dbo.fn_calculate_implied_probability(@odds_american INT)
RETURNS DECIMAL(10,6)
AS
BEGIN
    DECLARE @implied_prob DECIMAL(10,6);
    
    IF @odds_american > 0
        SET @implied_prob = 100.0 / (@odds_american + 100.0);
    ELSE
        SET @implied_prob = ABS(@odds_american) / (ABS(@odds_american) + 100.0);
    
    RETURN @implied_prob;
END;
GO

-- =====================================================
-- FUNCTION: Convert American Odds to Decimal Odds
-- =====================================================
CREATE FUNCTION dbo.fn_american_to_decimal(@odds_american INT)
RETURNS DECIMAL(10,4)
AS
BEGIN
    DECLARE @decimal_odds DECIMAL(10,4);
    
    IF @odds_american > 0
        SET @decimal_odds = (@odds_american / 100.0) + 1.0;
    ELSE
        SET @decimal_odds = (100.0 / ABS(@odds_american)) + 1.0;
    
    RETURN @decimal_odds;
END;
GO

-- =====================================================
-- STORED PROCEDURE: Calculate Expected Value for All Odds
-- This procedure calculates fair probability and EV
-- FIXED: Using CTE with OVER clause for PERCENTILE_CONT
-- =====================================================
CREATE PROCEDURE sp_calculate_expected_value
AS
BEGIN
    SET NOCOUNT ON;
    
    -- Clear existing EV results
    TRUNCATE TABLE expected_value_results;
    
    -- Step 1: Calculate fair probability (median) for each market
    -- Using a CTE with PERCENTILE_CONT and OVER clause
    WITH MarketFairProbability AS (
        SELECT 
            market_id,
            PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY implied_probability) 
                OVER (PARTITION BY market_id) AS fair_probability
        FROM odds
    ),
    DistinctMarketFairProb AS (
        SELECT DISTINCT 
            market_id,
            fair_probability
        FROM MarketFairProbability
    )
    -- Step 2: Calculate EV for each odds entry
    INSERT INTO expected_value_results (
        odds_id,
        fair_probability,
        expected_value,
        edge_percentage,
        edge_flag
    )
    SELECT 
        o.id AS odds_id,
        mfp.fair_probability,
        -- EV = (fair_prob * decimal_odds) - 1
        (mfp.fair_probability * o.odds_decimal) - 1 AS expected_value,
        -- Edge percentage
        ((mfp.fair_probability * o.odds_decimal) - 1) * 100 AS edge_percentage,
        -- Edge flag
        CASE 
            WHEN (mfp.fair_probability * o.odds_decimal) - 1 > 0 THEN 1
            ELSE 0
        END AS edge_flag
    FROM odds o
    INNER JOIN DistinctMarketFairProb mfp ON o.market_id = mfp.market_id;
    
    PRINT 'Expected value calculations completed for ' + CAST(@@ROWCOUNT AS VARCHAR) + ' odds entries.';
END;
GO

-- =====================================================
-- VIEW: Plus EV Opportunities
-- Returns all positive expected value betting opportunities
-- =====================================================
CREATE VIEW vw_plus_ev_opportunities AS
SELECT 
    -- Game Information
    g.id AS game_id,
    g.game_datetime,
    g.league,
    ht.name AS home_team,
    at.name AS away_team,
    
    -- Market Information
    m.market_type,
    m.selection,
    m.line_value,
    
    -- Sportsbook Information
    sb.name AS sportsbook,
    sb.region,
    
    -- Odds Information
    o.odds_american,
    o.odds_decimal,
    o.implied_probability,
    
    -- EV Calculations
    ev.fair_probability,
    ev.expected_value,
    ev.edge_percentage,
    ev.edge_flag,
    
    -- Metadata
    o.last_updated,
    
    -- Calculated Fields for Display
    CASE 
        WHEN m.market_type = 'moneyline' THEN 
            m.selection + ' to win'
        WHEN m.market_type = 'spread' THEN 
            m.selection + ' ' + CAST(m.line_value AS NVARCHAR(10))
        WHEN m.market_type = 'total' THEN 
            m.selection + ' ' + CAST(m.line_value AS NVARCHAR(10))
    END AS bet_description,
    
    -- Potential profit on $100 bet
    CASE 
        WHEN o.odds_american > 0 THEN o.odds_american
        ELSE 100.0 / (ABS(o.odds_american) / 100.0)
    END AS profit_on_100
    
FROM expected_value_results ev
INNER JOIN odds o ON ev.odds_id = o.id
INNER JOIN markets m ON o.market_id = m.id
INNER JOIN games g ON m.game_id = g.id
INNER JOIN teams ht ON g.home_team_id = ht.id
INNER JOIN teams at ON g.away_team_id = at.id
INNER JOIN sportsbooks sb ON o.sportsbook_id = sb.id
WHERE ev.edge_flag = 1 -- Only positive EV
AND g.status = 'scheduled' -- Only upcoming games
AND g.game_datetime > GETDATE(); -- Only future games
GO

-- =====================================================
-- SEED DATA: SPORTSBOOKS
-- =====================================================
INSERT INTO sportsbooks (name, url, region) VALUES
('DraftKings', 'https://www.draftkings.com', 'US'),
('FanDuel', 'https://www.fanduel.com', 'US'),
('BetMGM', 'https://www.betmgm.com', 'US'),
('Caesars', 'https://www.caesars.com/sportsbook', 'US'),
('PointsBet', 'https://www.pointsbet.com', 'US'),
('BetRivers', 'https://www.betrivers.com', 'US'),
('Bet365', 'https://www.bet365.com', 'UK'),
('WynnBET', 'https://www.wynnbet.com', 'US');

-- =====================================================
-- SEED DATA: TEAMS (NBA)
-- =====================================================
INSERT INTO teams (name, league, abbreviation, city) VALUES
('Los Angeles Lakers', 'NBA', 'LAL', 'Los Angeles'),
('Boston Celtics', 'NBA', 'BOS', 'Boston'),
('Golden State Warriors', 'NBA', 'GSW', 'San Francisco'),
('Milwaukee Bucks', 'NBA', 'MIL', 'Milwaukee'),
('Phoenix Suns', 'NBA', 'PHX', 'Phoenix'),
('Miami Heat', 'NBA', 'MIA', 'Miami'),
('Denver Nuggets', 'NBA', 'DEN', 'Denver'),
('Philadelphia 76ers', 'NBA', 'PHI', 'Philadelphia'),
('Dallas Mavericks', 'NBA', 'DAL', 'Dallas'),
('Brooklyn Nets', 'NBA', 'BKN', 'Brooklyn');

-- =====================================================
-- SEED DATA: TEAMS (NFL)
-- =====================================================
INSERT INTO teams (name, league, abbreviation, city) VALUES
('Kansas City Chiefs', 'NFL', 'KC', 'Kansas City'),
('Buffalo Bills', 'NFL', 'BUF', 'Buffalo'),
('San Francisco 49ers', 'NFL', 'SF', 'San Francisco'),
('Philadelphia Eagles', 'NFL', 'PHI', 'Philadelphia'),
('Cincinnati Bengals', 'NFL', 'CIN', 'Cincinnati');

-- =====================================================
-- SEED DATA: GAMES
-- =====================================================
DECLARE @tomorrow DATETIME2 = DATEADD(DAY, 1, GETDATE());
DECLARE @two_days DATETIME2 = DATEADD(DAY, 2, GETDATE());
DECLARE @three_days DATETIME2 = DATEADD(DAY, 3, GETDATE());

INSERT INTO games (home_team_id, away_team_id, game_datetime, league, status) VALUES
-- NBA Games
(1, 2, DATEADD(HOUR, 19, @tomorrow), 'NBA', 'scheduled'), -- Lakers vs Celtics
(3, 4, DATEADD(HOUR, 20, @tomorrow), 'NBA', 'scheduled'), -- Warriors vs Bucks
(5, 6, DATEADD(HOUR, 19, @two_days), 'NBA', 'scheduled'), -- Suns vs Heat
(7, 8, DATEADD(HOUR, 18, @two_days), 'NBA', 'scheduled'), -- Nuggets vs 76ers
(9, 10, DATEADD(HOUR, 19, @three_days), 'NBA', 'scheduled'), -- Mavericks vs Nets
-- NFL Games
(11, 12, DATEADD(HOUR, 13, @tomorrow), 'NFL', 'scheduled'), -- Chiefs vs Bills
(13, 14, DATEADD(HOUR, 16, @tomorrow), 'NFL', 'scheduled'); -- 49ers vs Eagles

-- =====================================================
-- SEED DATA: MARKETS
-- Creating moneyline, spread, and total markets for each game
-- =====================================================

-- Game 1: Lakers vs Celtics
INSERT INTO markets (game_id, market_type, selection, line_value) VALUES
(1, 'moneyline', 'home', NULL),
(1, 'moneyline', 'away', NULL),
(1, 'spread', 'home', -3.5),
(1, 'spread', 'away', 3.5),
(1, 'total', 'over', 225.5),
(1, 'total', 'under', 225.5);

-- Game 2: Warriors vs Bucks
INSERT INTO markets (game_id, market_type, selection, line_value) VALUES
(2, 'moneyline', 'home', NULL),
(2, 'moneyline', 'away', NULL),
(2, 'spread', 'home', 2.5),
(2, 'spread', 'away', -2.5),
(2, 'total', 'over', 230.5),
(2, 'total', 'under', 230.5);

-- Game 3: Suns vs Heat
INSERT INTO markets (game_id, market_type, selection, line_value) VALUES
(3, 'moneyline', 'home', NULL),
(3, 'moneyline', 'away', NULL),
(3, 'spread', 'home', -5.5),
(3, 'spread', 'away', 5.5),
(3, 'total', 'over', 218.5),
(3, 'total', 'under', 218.5);

-- Game 4: Nuggets vs 76ers
INSERT INTO markets (game_id, market_type, selection, line_value) VALUES
(4, 'moneyline', 'home', NULL),
(4, 'moneyline', 'away', NULL),
(4, 'spread', 'home', -1.5),
(4, 'spread', 'away', 1.5),
(4, 'total', 'over', 222.5),
(4, 'total', 'under', 222.5);

-- Game 5: Mavericks vs Nets
INSERT INTO markets (game_id, market_type, selection, line_value) VALUES
(5, 'moneyline', 'home', NULL),
(5, 'moneyline', 'away', NULL),
(5, 'spread', 'home', -4.5),
(5, 'spread', 'away', 4.5),
(5, 'total', 'over', 228.5),
(5, 'total', 'under', 228.5);

-- Game 6: Chiefs vs Bills (NFL)
INSERT INTO markets (game_id, market_type, selection, line_value) VALUES
(6, 'moneyline', 'home', NULL),
(6, 'moneyline', 'away', NULL),
(6, 'spread', 'home', -2.5),
(6, 'spread', 'away', 2.5),
(6, 'total', 'over', 52.5),
(6, 'total', 'under', 52.5);

-- Game 7: 49ers vs Eagles (NFL)
INSERT INTO markets (game_id, market_type, selection, line_value) VALUES
(7, 'moneyline', 'home', NULL),
(7, 'moneyline', 'away', NULL),
(7, 'spread', 'home', 3.5),
(7, 'spread', 'away', -3.5),
(7, 'total', 'over', 47.5),
(7, 'total', 'under', 47.5);

-- =====================================================
-- SEED DATA: ODDS
-- Creating realistic odds with intentional +EV opportunities
-- =====================================================

-- Lakers vs Celtics - Moneyline (Market IDs 1-2)
-- Creating a +EV opportunity on Lakers at PointsBet
INSERT INTO odds (market_id, sportsbook_id, odds_american, odds_decimal, implied_probability) VALUES
(1, 1, -150, dbo.fn_american_to_decimal(-150), dbo.fn_calculate_implied_probability(-150)), -- DraftKings
(1, 2, -145, dbo.fn_american_to_decimal(-145), dbo.fn_calculate_implied_probability(-145)), -- FanDuel
(1, 3, -155, dbo.fn_american_to_decimal(-155), dbo.fn_calculate_implied_probability(-155)), -- BetMGM
(1, 5, -135, dbo.fn_american_to_decimal(-135), dbo.fn_calculate_implied_probability(-135)), -- PointsBet (+EV)
(2, 1, 130, dbo.fn_american_to_decimal(130), dbo.fn_calculate_implied_probability(130)), -- DraftKings
(2, 2, 125, dbo.fn_american_to_decimal(125), dbo.fn_calculate_implied_probability(125)), -- FanDuel
(2, 3, 135, dbo.fn_american_to_decimal(135), dbo.fn_calculate_implied_probability(135)); -- BetMGM

-- Lakers vs Celtics - Spread (Market IDs 3-4)
INSERT INTO odds (market_id, sportsbook_id, odds_american, odds_decimal, implied_probability) VALUES
(3, 1, -110, dbo.fn_american_to_decimal(-110), dbo.fn_calculate_implied_probability(-110)),
(3, 2, -108, dbo.fn_american_to_decimal(-108), dbo.fn_calculate_implied_probability(-108)),
(3, 4, -105, dbo.fn_american_to_decimal(-105), dbo.fn_calculate_implied_probability(-105)), -- Caesars (+EV)
(4, 1, -110, dbo.fn_american_to_decimal(-110), dbo.fn_calculate_implied_probability(-110)),
(4, 2, -112, dbo.fn_american_to_decimal(-112), dbo.fn_calculate_implied_probability(-112));

-- Lakers vs Celtics - Total (Market IDs 5-6)
INSERT INTO odds (market_id, sportsbook_id, odds_american, odds_decimal, implied_probability) VALUES
(5, 1, -110, dbo.fn_american_to_decimal(-110), dbo.fn_calculate_implied_probability(-110)),
(5, 2, -115, dbo.fn_american_to_decimal(-115), dbo.fn_calculate_implied_probability(-115)),
(5, 6, -105, dbo.fn_american_to_decimal(-105), dbo.fn_calculate_implied_probability(-105)), -- BetRivers (+EV)
(6, 1, -110, dbo.fn_american_to_decimal(-110), dbo.fn_calculate_implied_probability(-110)),
(6, 2, -105, dbo.fn_american_to_decimal(-105), dbo.fn_calculate_implied_probability(-105));

-- Warriors vs Bucks - Moneyline (Market IDs 7-8)
INSERT INTO odds (market_id, sportsbook_id, odds_american, odds_decimal, implied_probability) VALUES
(7, 1, 115, dbo.fn_american_to_decimal(115), dbo.fn_calculate_implied_probability(115)),
(7, 2, 120, dbo.fn_american_to_decimal(120), dbo.fn_calculate_implied_probability(120)),
(7, 3, 110, dbo.fn_american_to_decimal(110), dbo.fn_calculate_implied_probability(110)),
(7, 8, 125, dbo.fn_american_to_decimal(125), dbo.fn_calculate_implied_probability(125)), -- WynnBET (+EV)
(8, 1, -135, dbo.fn_american_to_decimal(-135), dbo.fn_calculate_implied_probability(-135)),
(8, 2, -140, dbo.fn_american_to_decimal(-140), dbo.fn_calculate_implied_probability(-140)),
(8, 3, -130, dbo.fn_american_to_decimal(-130), dbo.fn_calculate_implied_probability(-130));

-- Suns vs Heat - Spread (Market IDs 11-12)
INSERT INTO odds (market_id, sportsbook_id, odds_american, odds_decimal, implied_probability) VALUES
(11, 1, -110, dbo.fn_american_to_decimal(-110), dbo.fn_calculate_implied_probability(-110)),
(11, 2, -112, dbo.fn_american_to_decimal(-112), dbo.fn_calculate_implied_probability(-112)),
(11, 3, -108, dbo.fn_american_to_decimal(-108), dbo.fn_calculate_implied_probability(-108)),
(11, 5, -102, dbo.fn_american_to_decimal(-102), dbo.fn_calculate_implied_probability(-102)), -- PointsBet (+EV)
(12, 1, -110, dbo.fn_american_to_decimal(-110), dbo.fn_calculate_implied_probability(-110)),
(12, 2, -108, dbo.fn_american_to_decimal(-108), dbo.fn_calculate_implied_probability(-108));

-- Chiefs vs Bills - Moneyline (Market IDs 25-26)
INSERT INTO odds (market_id, sportsbook_id, odds_american, odds_decimal, implied_probability) VALUES
(25, 1, -120, dbo.fn_american_to_decimal(-120), dbo.fn_calculate_implied_probability(-120)),
(25, 2, -118, dbo.fn_american_to_decimal(-118), dbo.fn_calculate_implied_probability(-118)),
(25, 3, -125, dbo.fn_american_to_decimal(-125), dbo.fn_calculate_implied_probability(-125)),
(25, 4, -110, dbo.fn_american_to_decimal(-110), dbo.fn_calculate_implied_probability(-110)), -- Caesars (+EV)
(26, 1, 100, dbo.fn_american_to_decimal(100), dbo.fn_calculate_implied_probability(100)),
(26, 2, -102, dbo.fn_american_to_decimal(-102), dbo.fn_calculate_implied_probability(-102)),
(26, 3, 105, dbo.fn_american_to_decimal(105), dbo.fn_calculate_implied_probability(105));

-- Chiefs vs Bills - Total Over (Market ID 29)
INSERT INTO odds (market_id, sportsbook_id, odds_american, odds_decimal, implied_probability) VALUES
(29, 1, -110, dbo.fn_american_to_decimal(-110), dbo.fn_calculate_implied_probability(-110)),
(29, 2, -115, dbo.fn_american_to_decimal(-115), dbo.fn_calculate_implied_probability(-115)),
(29, 3, -112, dbo.fn_american_to_decimal(-112), dbo.fn_calculate_implied_probability(-112)),
(29, 6, -105, dbo.fn_american_to_decimal(-105), dbo.fn_calculate_implied_probability(-105)); -- BetRivers (+EV)

-- =====================================================
-- CALCULATE EXPECTED VALUE
-- Run the stored procedure to populate EV results
-- =====================================================
EXEC sp_calculate_expected_value;
GO

-- =====================================================
-- EXAMPLE QUERIES
-- =====================================================

-- Query 1: Top 20 +EV Opportunities
SELECT TOP 20
    game_datetime,
    league,
    home_team + ' vs ' + away_team AS matchup,
    bet_description,
    sportsbook,
    odds_american,
    CAST(implied_probability * 100 AS DECIMAL(5,2)) AS implied_prob_pct,
    CAST(fair_probability * 100 AS DECIMAL(5,2)) AS fair_prob_pct,
    CAST(edge_percentage AS DECIMAL(5,2)) AS edge_pct,
    CAST(profit_on_100 AS DECIMAL(10,2)) AS profit_on_100_bet
FROM vw_plus_ev_opportunities
WHERE expected_value > 0
ORDER BY expected_value DESC;

-- Query 2: +EV Opportunities by League
SELECT 
    league,
    COUNT(*) AS num_opportunities,
    AVG(edge_percentage) AS avg_edge_pct,
    MAX(edge_percentage) AS max_edge_pct
FROM vw_plus_ev_opportunities
WHERE expected_value > 0
GROUP BY league
ORDER BY avg_edge_pct DESC;

-- Query 3: +EV Opportunities by Sportsbook
SELECT 
    sportsbook,
    COUNT(*) AS num_opportunities,
    AVG(edge_percentage) AS avg_edge_pct,
    MAX(edge_percentage) AS max_edge_pct
FROM vw_plus_ev_opportunities
WHERE expected_value > 0
GROUP BY sportsbook
ORDER BY num_opportunities DESC;

-- Query 4: +EV Opportunities by Market Type
SELECT 
    market_type,
    COUNT(*) AS num_opportunities,
    AVG(edge_percentage) AS avg_edge_pct
FROM vw_plus_ev_opportunities
WHERE expected_value > 0
GROUP BY market_type
ORDER BY num_opportunities DESC;

-- Query 5: Detailed View of Best Opportunity
SELECT TOP 1
    *
FROM vw_plus_ev_opportunities
WHERE expected_value > 0
ORDER BY expected_value DESC;

GO

-- =====================================================
-- MAINTENANCE PROCEDURES
-- =====================================================

-- Procedure to refresh EV calculations (run periodically)
CREATE PROCEDURE sp_refresh_ev_calculations
AS
BEGIN
    EXEC sp_calculate_expected_value;
    PRINT 'Expected value calculations refreshed at ' + CONVERT(VARCHAR, GETDATE(), 120);
END;
GO

-- Procedure to clean up old games
CREATE PROCEDURE sp_cleanup_old_games
    @days_old INT = 7
AS
BEGIN
    DELETE FROM games
    WHERE game_datetime < DATEADD(DAY, -@days_old, GETDATE())
    AND status = 'completed';
    
    PRINT 'Cleaned up games older than ' + CAST(@days_old AS VARCHAR) + ' days';
END;
GO

-- =====================================================
-- SUMMARY STATISTICS VIEW
-- =====================================================
CREATE VIEW vw_betting_summary AS
SELECT 
    (SELECT COUNT(*) FROM games WHERE status = 'scheduled') AS upcoming_games,
    (SELECT COUNT(*) FROM markets) AS total_markets,
    (SELECT COUNT(*) FROM odds) AS total_odds_entries,
    (SELECT COUNT(*) FROM expected_value_results WHERE edge_flag = 1) AS plus_ev_opportunities,
    (SELECT AVG(edge_percentage) FROM expected_value_results WHERE edge_flag = 1) AS avg_edge_percentage,
    (SELECT MAX(edge_percentage) FROM expected_value_results WHERE edge_flag = 1) AS max_edge_percentage,
    (SELECT COUNT(DISTINCT sportsbook_id) FROM odds) AS active_sportsbooks;
GO

-- Display summary
SELECT * FROM vw_betting_summary;

-- =====================================================
-- FINAL OUTPUT: Display Top +EV Opportunities
-- =====================================================
PRINT '========================================';
PRINT 'TOP +EV BETTING OPPORTUNITIES';
PRINT '========================================';
PRINT '';

SELECT TOP 20
    ROW_NUMBER() OVER (ORDER BY expected_value DESC) AS rank,
    FORMAT(game_datetime, 'MM/dd/yyyy HH:mm') AS game_time,
    league,
    home_team + ' vs ' + away_team AS matchup,
    bet_description AS bet,
    sportsbook,
    CASE 
        WHEN odds_american > 0 THEN '+' + CAST(odds_american AS VARCHAR)
        ELSE CAST(odds_american AS VARCHAR)
    END AS odds,
    CAST(edge_percentage AS DECIMAL(5,2)) AS edge_pct,
    '$' + CAST(CAST(profit_on_100 AS DECIMAL(10,2)) AS VARCHAR) AS profit_on_100
FROM vw_plus_ev_opportunities
WHERE expected_value > 0
ORDER BY expected_value DESC;

PRINT '';
PRINT '========================================';
PRINT 'Database setup complete!';
PRINT 'Use: SELECT * FROM vw_plus_ev_opportunities';
PRINT '========================================';
