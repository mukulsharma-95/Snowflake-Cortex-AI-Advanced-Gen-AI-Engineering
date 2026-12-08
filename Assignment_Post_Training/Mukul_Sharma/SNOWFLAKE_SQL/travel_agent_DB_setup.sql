-- ============================================================================
-- HORIZON VOYAGES — SNOWFLAKE CORTEX SEARCH RAG DATABASE SETUP
-- File: snowflake_SQL/travel_policies_DB_setup.sql
-- Purpose: Provision warehouse, database, schema, internal stage, knowledge
--          base table, sample travel policy/guide rows, and Cortex Search
--          service for the Horizon Voyages RAG chatbot.
-- ============================================================================

-- 1. Provision Compute Warehouse
CREATE OR REPLACE WAREHOUSE TRAVEL_RAG_WH
  WITH
    WAREHOUSE_SIZE = 'X-SMALL'
    AUTO_SUSPEND = 120
    AUTO_RESUME = TRUE
    INITIALLY_SUSPENDED = TRUE
    COMMENT = 'Warehouse for Horizon Voyages RAG ingestion, Cortex Search, and inference';

-- 2. Provision Database, Schema, and Stage
CREATE DATABASE IF NOT EXISTS TRAVEL_RAG_DB
  COMMENT = 'Database for Horizon Voyages travel policies, itineraries, and RAG assets';

CREATE SCHEMA IF NOT EXISTS TRAVEL_RAG_DB.ASSISTANT
  COMMENT = 'Schema containing travel knowledge chunks and Cortex Search service';

USE ROLE SYSADMIN;
USE WAREHOUSE TRAVEL_RAG_WH;
USE DATABASE TRAVEL_RAG_DB;
USE SCHEMA ASSISTANT;

-- Optional internal stage if uploading raw files via SnowSQL / PUT
CREATE STAGE IF NOT EXISTS TRAVEL_CONTEXT_STAGE
  DIRECTORY = (ENABLE = TRUE)
  COMMENT = 'Stage for Horizon Voyages context documents (e.g., Travel_Policy.txt)';

-- 3. Create Knowledge Base Table
CREATE OR REPLACE TABLE TRAVEL_DOCS (
  DOC_ID        VARCHAR(50)    NOT NULL,
  TITLE         VARCHAR(255)   NOT NULL,
  CATEGORY      VARCHAR(100)   NOT NULL,
  SOURCE_FILE   VARCHAR(255)   NOT NULL,
  CONTENT_CHUNK VARCHAR(16777216) NOT NULL,
  UPDATED_AT    TIMESTAMP_NTZ  DEFAULT CURRENT_TIMESTAMP()
);

-- 4. Seed Travel Policy, Cruise, Itinerary & Loyalty Chunks (from Travel_Policy.txt)
TRUNCATE TABLE IF EXISTS TRAVEL_DOCS;

INSERT INTO TRAVEL_DOCS (DOC_ID, TITLE, CATEGORY, SOURCE_FILE, CONTENT_CHUNK)
VALUES
  (
    'DOC-001',
    'Purpose And Scope — Horizon Voyages Policy Manual',
    'Policies',
    'Travel_Policy.txt',
    '1. PURPOSE AND SCOPE
This policy document outlines the standard rules, eligibility windows, fee structures, documentation requirements, and loyalty benefits governing travel packages, flight-hotel bundles, cruises, and guided itineraries booked through Horizon Voyages. Customer support agents and automated concierge assistants must use these guidelines when advising travelers.'
  ),
  (
    'DOC-002',
    'Booking, Modifications & Cancellation Rules',
    'Policies',
    'Travel_Policy.txt',
    '2. BOOKING, MODIFICATIONS & CANCELLATION RULES

2.1 Standard Economy Packages
- Free Modification Window: Standard economy packages may be modified without administrative change fees up to 72 hours prior to scheduled departure.
- Fare Differences: While change fees are waived within the 72-hour window, travelers remain responsible for any upward fare or room-rate differences.
- Late Cancellations (Within 72 Hours): Cancellations made fewer than 72 hours before departure incur a 50% cancellation penalty unless covered by Cancel-For-Any-Reason (CFAR) protection.
- No-Shows: Failure to check in or board without prior notice results in 100% forfeiture of the package value.

2.2 Cancel-For-Any-Reason (CFAR) Travel Protection
- Enrollment Deadline: CFAR protection must be purchased within 14 calendar days of the initial booking deposit.
- Reimbursement Rate: Reimburses up to 75% of non-refundable trip costs (issued as 50% cash refund to original payment method and 25% future travel credit).
- Notice Requirement: To qualify for CFAR reimbursement, the traveler must cancel at least 48 hours prior to scheduled departure.

2.3 Group Bookings (10 or More Travelers)
- Deposit Requirement: Group reservations require a 20% non-refundable deposit within 21 days of quote confirmation.
- Manifest Deadline: Final passenger names, dates of birth, and passport details must be submitted at least 30 days prior to departure.
- Name Changes: Minor spelling corrections are free up to 7 days before travel; full passenger substitutions within 30 days incur a $75 administrative fee per ticket.'
  ),
  (
    'DOC-003',
    'International Documentation, Visas & Cruise Guidelines',
    'Cruises',
    'Travel_Policy.txt',
    '3. INTERNATIONAL DOCUMENTATION, VISAS & CRUISE GUIDELINES

3.1 Passport & Entry Requirements
- 6-Month Validity Rule: All international travelers must hold a valid passport expiring at least 6 months beyond the scheduled return date.
- Blank Pages: Passports must contain at least two blank visa pages prior to departure.
- Visa & Authorization Responsibility: Non-EU and international travelers must verify Schengen, ETIAS, or country-specific visa requirements at least 45 days before departure. Horizon Voyages is not liable for denied boarding due to incomplete travel documentation.

3.2 Mediterranean & Coastal Cruise Policies
- Shore Excursions (Cruise-Booked): Guarantees that the vessel will wait if a tour is delayed, or Horizon Voyages will cover onward transportation to the next port of call.
- Shore Excursions (Independent): Permitted at all ports of call, but ships depart strictly on schedule and will not wait for delayed independent tours.
- Onboard Dress Code (Daytime & Main Dining Rooms): Smart-casual attire (collared shirts, sundresses, tailored shorts; swimwear and tank tops are restricted to pool decks).
- Onboard Dress Code (Gala & Captain''s Nights): Cocktail, formal, or resort-evening attire is encouraged but optional.'
  ),
  (
    'DOC-004',
    'Curated Itinerary Guidelines - Japan (Kyoto & Nara)',
    'Itineraries',
    'Travel_Policy.txt',
    '4. CURATED ITINERARY GUIDELINES - JAPAN (KYOTO & NARA)

4.1 5-Day Autumn Heritage & Rail Itinerary
- Seasonal Window: Peak autumn foliage (koyo) in Kyoto and Nara typically occurs between mid-November and early December.
- Day 1 (Arrival & Historic Gion): Check-in at Kyoto Station area hotel, evening walking tour of Gion district, and visit to Kennin-ji Temple.
- Day 2 (Arashiyama West): Early arrival before 8:00 AM at Arashiyama Bamboo Grove to avoid peak crowds, followed by Tenryu-ji Temple and Togetsukyo Bridge.
- Day 3 (Fushimi Inari & Uji): Dawn hike through Fushimi Inari Taisha''s vermilion torii gates, afternoon train to Uji for ceremonial matcha tasting and Byodo-in Temple.
- Day 4 (Nara Day Trip): Morning express rail to Nara Park, Todai-ji Great Buddha Hall, and Kasuga Taisha Shrine.
- Day 5 (Markets & Departure): Morning street-food tour at Nishiki Market followed by afternoon Shinkansen bullet train transfer to Tokyo or Kansai Airport (KIX).
- Local Transit Advisory: Travelers should purchase a rechargeable IC transit card (ICOCA or Suica) upon arrival for seamless tap-and-go access across local Kyoto buses, subways, and JR Nara lines.'
  ),
  (
    'DOC-005',
    'Horizon Voyager Loyalty Program',
    'Loyalty',
    'Travel_Policy.txt',
    '5. HORIZON VOYAGER LOYALTY PROGRAM

5.1 Membership Tiers & Benefits
- Voyager Base: Free upon signup; earns 2 points per $1 on bundles; late checkout subject to paid fee; no lounge passes; no partner airline priority boarding.
- Voyager Silver: Requires 25,000 points or 3 trips per year; earns 5 points per $1 on bundles; complimentary late checkout subject to availability; no lounge passes; no partner airline priority boarding.
- Voyager Gold: Requires 75,000 points or 8 trips per year; earns 8 points per $1 on bundles; guaranteed late checkout until 2:00 PM; 2 complimentary airport lounge passes per year; priority boarding on partner airlines.

5.2 Points Expiration & Redemption
- Expiration Policy: Voyager points do not expire provided the member records at least one qualifying earning or redemption activity every 24 months.
- Minimum Redemption: Points may be redeemed starting at 5,000 points ($50 value) toward any hotel, flight, or cruise booking.'
  ),
  (
    'DOC-006',
    'Frequently Asked Questions (FAQ) — Travel Policies & Perks',
    'Policies',
    'Travel_Policy.txt',
    '6. FREQUENTLY ASKED QUESTIONS (FAQ)

Q1: Can I add CFAR travel protection two weeks after paying my deposit?
A: CFAR protection can only be added within 14 calendar days of your initial deposit. After day 14, only standard medical and baggage travel insurance is available.

Q2: What happens if my independent tour bus gets stuck in traffic during a Mediterranean cruise?
A: Ships do not wait for delayed independent excursions. Travelers who miss boarding must arrange and fund their own travel to the next port. Booking shore excursions directly through Horizon Voyages guarantees vessel wait times or onward transport.

Q3: Do my Voyager Gold lounge passes roll over if I do not use them?
A: No. The two annual airport lounge passes reset at the end of each membership calendar year and do not carry over.'
  );

-- 5. Create Snowflake Cortex Search Service
CREATE OR REPLACE CORTEX SEARCH SERVICE TRAVEL_RAG_DB.ASSISTANT.TRAVEL_SEARCH_SERVICE
  ON CONTENT_CHUNK
  ATTRIBUTES DOC_ID, TITLE, CATEGORY, SOURCE_FILE
  WAREHOUSE = TRAVEL_RAG_WH
  TARGET_LAG = '1 hour'
AS (
  SELECT
    DOC_ID,
    TITLE,
    CATEGORY,
    SOURCE_FILE,
    CONTENT_CHUNK
  FROM TRAVEL_RAG_DB.ASSISTANT.TRAVEL_DOCS
);

-- 6. Verification & Smoke Test Queries
SHOW CORTEX SEARCH SERVICES IN SCHEMA TRAVEL_RAG_DB.ASSISTANT;
DESC CORTEX SEARCH SERVICE TRAVEL_RAG_DB.ASSISTANT.TRAVEL_SEARCH_SERVICE;

SELECT
  PARSE_JSON(
    SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
      'TRAVEL_RAG_DB.ASSISTANT.TRAVEL_SEARCH_SERVICE',
      '{
        "query": "Can I cancel an economy trip 48 hours before departure?",
        "columns": ["DOC_ID", "TITLE", "CATEGORY", "CONTENT_CHUNK"],
        "filter": {"@eq": {"CATEGORY": "Policies"}},
        "limit": 2
      }'
    )
  ) AS SEARCH_TEST_RESULT;
