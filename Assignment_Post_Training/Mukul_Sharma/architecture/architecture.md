Here is the consolidated, all-in-one `architecture.md` file. It combines the system overview, end-to-end data flow, component matrix, database schema, Snowflake DDL setup, prompt engineering & retrieval mechanics, runtime execution sequence, repository layout, deployment modes (Streamlit in Snowflake vs. Local), security/RBAC governance, and observability/cost design into a single comprehensive Markdown document.

```markdown
# System Architecture — Horizon Voyages Travel RAG Assistant

## 1. Executive Overview
The **Horizon Voyages Travel RAG Assistant** is an enterprise Retrieval-Augmented Generation (RAG) chatbot built natively on **Snowflake Cortex AI** and **Streamlit**. It enables travelers, concierge agents, and support staff to query proprietary travel policies, curated multi-day itineraries, cruise requirements, and loyalty program perks in natural language.

By combining **Snowflake Cortex Search** (managed hybrid vector + keyword retrieval) with **`SNOWFLAKE.CORTEX.COMPLETE`** (serverless LLM inference), all document indexing, semantic retrieval, and response generation occur strictly inside Snowflake's governance and security boundary with zero external data movement.

---

## 2. End-to-End Architecture & Data Flow

The system operates across two decoupled pipelines: an **Asynchronous Ingestion & Indexing Pipeline** and a **Synchronous Real-Time Query & Generation Pipeline**.

### 2.1 Ingestion & Indexing Pipeline (Offline / Scheduled Sync)
1. **Document Preparation:** Source travel knowledge documents (`.md`, `.txt`, or pre-chunked `.pdf` guides) are segmented into self-contained semantic passages (`CONTENT_CHUNK`) enriched with metadata (`DOC_ID`, `TITLE`, `CATEGORY`, `SOURCE_FILE`).
2. **Table Persistence:** Records are loaded into the base table `TRAVEL_RAG_DB.ASSISTANT.TRAVEL_DOCS`.
3. **Managed Hybrid Indexing:** `TRAVEL_SEARCH_SERVICE` monitors `TRAVEL_DOCS` via automated change tracking (`TARGET_LAG = '1 hour'`), automatically generating dense vector embeddings alongside lexical (BM25) keyword indexes and semantic reranking structures.

### 2.2 Real-Time RAG Query Pipeline (Interactive Runtime)
1. **User Interaction (`Streamlit UI`):** The user enters a natural-language question, optionally selects a `CATEGORY` metadata filter (`All`, `Policies`, `Itineraries`, `Cruises`, `Loyalty`), chooses an LLM backend, and sets retrieval depth (`top_k`).
2. **Hybrid Retrieval (`snowflake.core.Root`):** The application invokes the Cortex Search Python SDK against `TRAVEL_SEARCH_SERVICE`, combining semantic similarity and keyword matching with exact `@eq` metadata filtering to return the top-$k$ most relevant chunks.
3. **Context & Memory Assembly:** Retrieved chunks are formatted with numbered citation tags (`[Source 1]`, `[Source 2]`, ...) and combined with the trailing 4 turns of conversation history from `st.session_state.messages`.
4. **Grounded LLM Inference (`SNOWFLAKE.CORTEX.COMPLETE`):** A strict system prompt constrains the selected model (`claude-3-7-sonnet`, `mistral-large2`, or `llama3.1-70b`) to synthesize an answer exclusively from the supplied context chunks and cite sources inline.
5. **Verifiable Response Rendering:** Streamlit renders the final Markdown response alongside an expandable **Retrieved Context Sources** drawer showing the exact source document IDs, filenames, and text passages used.

---

## 3. Component Architecture Matrix

| Layer | Technology / Snowflake Object | Role & Technical Responsibility |
| :--- | :--- | :--- |
| **Compute Engine** | `TRAVEL_RAG_WH` (`X-SMALL`) | Virtual warehouse powering DDL/DML operations, Cortex Search background index refreshes, and SQL-invoked LLM completions (`AUTO_SUSPEND = 120s`). |
| **Data Storage** | `TRAVEL_RAG_DB.ASSISTANT.TRAVEL_DOCS` | Relational source-of-truth table storing chunked travel text and filterable domain metadata. |
| **Retrieval & Embedding Engine** | `TRAVEL_SEARCH_SERVICE` | Managed Cortex Search Service handling embedding generation, hybrid vector/lexical indexing, semantic reranking, and metadata filtering. |
| **Application Orchestrator** | Python 3.10+ (`snowflake-snowpark-python`, `snowflake.core`) | Handles dual-mode session initialization, executes `cortex_search_services.search()`, constructs grounded prompts, and parses JSON completions. |
| **Generative Model Layer** | `SNOWFLAKE.CORTEX.COMPLETE` | Fully managed serverless LLM endpoint supporting `claude-3-7-sonnet`, `mistral-large2`, and `llama3.1-70b`. |
| **Presentation & State Layer** | `app.py` (Streamlit) | Interactive chat interface managing multi-turn message state (`st.session_state`), sidebar parameter controls, and expandable source citations. |

---

## 4. Data Model & Snowflake DDL Specification

### 4.1 Base Knowledge Table (`TRAVEL_DOCS`)
Each row represents one retrievable knowledge unit optimized for single-topic precision.

| Column Name | Data Type | Indexed / Attribute | Description |
| :--- | :--- | :--- | :--- |
| `DOC_ID` | `STRING` | Filterable Attribute | Unique chunk/document identifier (e.g., `DOC-001`). |
| `TITLE` | `STRING` | Filterable Attribute | Human-readable document title rendered in UI citations. |
| `CATEGORY` | `STRING` | Filterable Attribute | Domain taxonomy (`Policies`, `Itineraries`, `Cruises`, `Loyalty`). |
| `SOURCE_FILE` | `STRING` | Filterable Attribute | Original source file reference for lineage and auditing. |
| `CONTENT_CHUNK` | `STRING` | **Search Index Target** | Raw text body embedded and indexed for hybrid search. |

### 4.2 Infrastructure & Search Service DDL
```sql
CREATE DATABASE IF NOT EXISTS TRAVEL_RAG_DB;
CREATE SCHEMA IF NOT EXISTS TRAVEL_RAG_DB.ASSISTANT;

CREATE OR REPLACE WAREHOUSE TRAVEL_RAG_WH
  WITH WAREHOUSE_SIZE = 'X-SMALL'
  AUTO_SUSPEND = 120
  AUTO_RESUME = TRUE
  INITIALLY_SUSPENDED = TRUE;

CREATE OR REPLACE TABLE TRAVEL_RAG_DB.ASSISTANT.TRAVEL_DOCS (
  DOC_ID        STRING,
  TITLE         STRING,
  CATEGORY      STRING,
  SOURCE_FILE   STRING,
  CONTENT_CHUNK STRING
);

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

```

---

## 5. Retrieval & Prompt Engineering Design

### 5.1 Hybrid Search Payload

When a user submits a query, `retrieve_travel_context()` constructs a structured search request via `snowflake.core.Root`:

* **Target Service:** `root.databases[db].schemas[schema].cortex_search_services[service]`
* **Returned Columns:** `["DOC_ID", "TITLE", "CATEGORY", "SOURCE_FILE", "CONTENT_CHUNK"]`
* **Top-$k$ Limit:** Configurable via sidebar slider (`default = 4`, range `1–8`).
* **Conditional Metadata Filter:** Applied only when `category != "All"`:
```json
{ "@eq": { "CATEGORY": "<selected_category>" } }

```



### 5.2 Grounding & Anti-Hallucination Prompt Contract

`generate_grounded_answer()` wraps the retrieved chunks into a deterministic instruction template:

1. **Strict Grounding Constraint:** Instructs the LLM to answer *only* using facts present in `Context Documents`.
2. **Graceful Abstention Fallback:** If the retrieved context lacks the answer, the model must explicitly state that the information is unavailable in current travel guides and direct the user to a Horizon Voyages advisor.
3. **Inline Attribution:** Requires `[Source N]` citations mapped to the numbered context blocks.
4. **Short-Term Conversational Memory:** Injects the last 4 messages (`chat_history[-4:]`) to resolve pronouns and follow-up references without exceeding context budgets.
5. **SQL Injection Safety:** Escapes single quotes (`replace("'", "''")`) before executing `SELECT SNOWFLAKE.CORTEX.COMPLETE(...)`.

---

## 6. Runtime Execution Sequence

1. **Session Initialization:** `get_snowflake_session()` attempts `get_active_session()` (for Streamlit in Snowflake) and falls back to `Session.builder.configs(st.secrets["connections"]["snowflake"]).create()` for local execution.
2. **Client Caching:** `init_clients()` caches the `snowflake.core.Root` object using `@st.cache_resource` to avoid redundant metadata handshakes across reruns.
3. **Query Submission:** User inputs a prompt via `st.chat_input()`, appending `{"role": "user", "content": user_query, "sources": []}` to `st.session_state.messages`.
4. **Context Retrieval:** `retrieve_travel_context()` queries `TRAVEL_SEARCH_SERVICE` and returns matching chunk dictionaries.
5. **Answer Synthesis:** `generate_grounded_answer()` calls `SNOWFLAKE.CORTEX.COMPLETE` and normalizes either plain-text or JSON-wrapped string outputs.
6. **UI Rendering & State Persistence:** Renders the assistant reply, populates the `Retrieved Context Sources` expander (when `show_sources=True`), and persists the response + source metadata in `st.session_state.messages`.

---

## 7. Deployment Topologies

### 7.1 Streamlit in Snowflake (SiS — Recommended Production Mode)

* **Execution Context:** Hosted directly inside Snowflake's managed container runtime.
* **Authentication:** Automatic pass-through via `get_active_session()` using the viewer's Snowflake role.
* **Dependencies:** Configured via Snowflake's built-in Anaconda channel (`streamlit`, `snowflake-snowpark-python`, `snowflake`).

### 7.2 Local Development / External Container Mode

* **Execution Context:** Executed locally via `streamlit run app.py` or deployed on an external app host.
* **Authentication:** Credentials supplied via `.streamlit/secrets.toml` under `[connections.snowflake]`.
* **Network Path:** Outbound HTTPS connection to `<account_locator>.snowflakecomputing.com`.

---

## 8. Repository Structure

```text
travel-cortex-rag/
├── architecture.md                     # Complete system architecture & technical specification
├── app.py                              # Streamlit RAG chatbot application (SiS & local dual-mode)
├── setup.sql                           # Snowflake database, warehouse, seed data & Cortex Search DDL
├── requirements.txt                    # Python package dependencies
├── data/                               # Source travel knowledge base files
│   ├── booking_and_cancellation_policy.md
│   ├── kyoto_autumn_itinerary.md
│   ├── mediterranean_cruise_faqs.md
│   └── voyager_rewards_perks.md
└── .streamlit/
    └── secrets.toml                    # Local Snowflake connection credentials (excluded from Git)

```

---

## 9. Security, Governance & Cost Management

* **Data Residency & Privacy:** Customer queries and proprietary travel documents never leave Snowflake's trust boundary; no third-party external API keys are required.
* **Role-Based Access Control (RBAC):**
* Application role requires `USAGE` on `TRAVEL_RAG_DB`, `TRAVEL_RAG_DB.ASSISTANT`, and `TRAVEL_RAG_WH`.
* Retrieval requires `USAGE` on `CORTEX SEARCH SERVICE TRAVEL_SEARCH_SERVICE`.
* Inference requires the `SNOWFLAKE.CORTEX_USER` database role.


* **Cost & Latency Controls:**
* `TRAVEL_RAG_WH` runs on `X-SMALL` with `AUTO_SUSPEND = 120` seconds to eliminate idle warehouse billing.
* `TARGET_LAG = '1 hour'` balances index freshness against background serverless embedding refresh costs (adjustable down to `'1 minute'` for near-real-time policy updates).
* `top_k` bounding (default 4 chunks) keeps prompt token consumption predictable across models.



---

## 10. Future Architectural Extensions

1. **Automated Document Ingestion Pipeline:** Add a Snowflake internal stage (`@TRAVEL_DOCS_STAGE`) paired with `SNOWFLAKE.CORTEX.PARSE_DOCUMENT` and `SNOWFLAKE.CORTEX.SPLIT_TEXT_RECURSIVE_CHARACTER` to ingest multi-page PDF brochures automatically.
2. **Conversational Query Rewriting:** Insert a lightweight LLM pre-processing step before `retrieve_travel_context()` to rewrite context-dependent follow-up questions (e.g., *"What about Gold members?"*) into standalone search queries.
3. **RAG Quality Evaluation:** Integrate **TruLens** (`trulens-providers-cortex`) to log and score **Context Relevance**, **Groundedness**, and **Answer Relevance** across production queries.

```

```
