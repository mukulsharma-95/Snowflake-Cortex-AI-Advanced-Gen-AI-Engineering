# System Architecture — Horizon Voyages Travel RAG Assistant

## 1. Overview
The **Horizon Voyages Travel RAG Assistant** is a Retrieval-Augmented Generation (RAG) chatbot built natively on **Snowflake Cortex AI** and **Streamlit**. It allows travelers and support agents to query proprietary company policies, curated itineraries, cruise guidelines, and loyalty tier rules in natural language without exposing internal data outside the Snowflake security perimeter.

---

## 2. High-Level Architecture Flow

1. **Data Ingestion & Storage (`TRAVEL_RAG_DB.ASSISTANT.TRAVEL_DOCS`):**
   * Structured and semi-structured travel documents (`.md`, `.txt`, or chunked `.pdf` files) are stored in a Snowflake table alongside metadata attributes (`DOC_ID`, `TITLE`, `CATEGORY`, `SOURCE_FILE`).
2. **Managed Indexing (`TRAVEL_SEARCH_SERVICE`):**
   * **Snowflake Cortex Search** automatically generates vector embeddings and keyword (BM25/lexical) indexes over `CONTENT_CHUNK` while keeping metadata filterable.
   * Automated change-tracking refreshes the index according to `TARGET_LAG = '1 hour'`.
3. **Interactive Frontend (`Streamlit`):**
   * Runs either natively via **Streamlit in Snowflake (SiS)** or locally via Snowpark session credentials.
   * Captures user prompts, conversation history (`st.session_state`), and metadata filter selections (`Category`).
4. **Hybrid Retrieval (`snowflake.core.Root`):**
   * Queries `TRAVEL_SEARCH_SERVICE` using semantic + keyword hybrid search, optionally applying `@eq` attribute filters (e.g., `CATEGORY = 'Policies'`), returning the top-$k$ most relevant chunks.
5. **Grounded Generation (`SNOWFLAKE.CORTEX.COMPLETE`):**
   * Injects retrieved context chunks and recent conversation turns into a strict system prompt instructing the LLM (`claude-3-7-sonnet`, `mistral-large2`, or `llama3.1-70b`) to answer solely from retrieved facts and cite sources (`[Source 1]`).

---

## 3. Component Breakdown

| Layer | Snowflake / App Component | Responsibility |
| :--- | :--- | :--- |
| **Compute** | `TRAVEL_RAG_WH` (`X-SMALL`) | Executes SQL queries, Cortex Search index refreshes, and `COMPLETE` inference calls with auto-suspend enabled. |
| **Storage** | `TRAVEL_RAG_DB.ASSISTANT.TRAVEL_DOCS` | Source-of-truth table storing document chunks and filterable metadata attributes. |
| **Retrieval Engine** | `TRAVEL_SEARCH_SERVICE` | Managed hybrid search (vector + lexical + semantic reranking) over `CONTENT_CHUNK`. |
| **Orchestration** | Python (`snowflake-snowpark-python`, `snowflake.core`) | Manages session authentication, executes search API calls, formats prompt templates, and parses JSON responses. |
| **Generation** | `SNOWFLAKE.CORTEX.COMPLETE` | Serverless LLM inference hosted inside Snowflake's governance boundary. |
| **Presentation** | `app.py` (Streamlit) | Renders chat UI, sidebar hyperparameter controls (`top_k`, model selector, category filter), and expandable source citations. |

---

## 4. Data Schema

### Source Table: `TRAVEL_DOCS`
```sql
CREATE TABLE TRAVEL_RAG_DB.ASSISTANT.TRAVEL_DOCS (
  DOC_ID        STRING, -- Unique document/chunk identifier (e.g., DOC-001)
  TITLE         STRING, -- Human-readable document title shown in citations
  CATEGORY      STRING, -- Filterable domain tag (Policies, Itineraries, Cruises, Loyalty)
  SOURCE_FILE   STRING, -- Original filename for auditability
  CONTENT_CHUNK STRING  -- Text passage indexed by Cortex Search
);
