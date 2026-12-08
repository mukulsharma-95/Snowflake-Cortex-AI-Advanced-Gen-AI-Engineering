import json
import streamlit as st
from snowflake.core import Root
from snowflake.snowpark import Session
from snowflake.snowpark.context import get_active_session

st.set_page_config(
    page_title="Horizon Voyages — Cortex Search Travel RAG Chatbot",
    page_icon="✈️",
    layout="wide",
)

DEFAULT_DB = "TRAVEL_RAG_DB"
DEFAULT_SCHEMA = "ASSISTANT"
DEFAULT_SERVICE = "TRAVEL_SEARCH_SERVICE"
DEFAULT_MODELS = [
    "claude-3-7-sonnet",
    "mistral-large2",
    "llama3.1-70b",
]


def get_snowflake_session() -> Session:
    """Return active SiS session when available, else connect via local secrets."""
    try:
        return get_active_session()
    except Exception:
        return Session.builder.configs(st.secrets["connections"]["snowflake"]).create()


@st.cache_resource
def get_cortex_root(_session: Session) -> Root:
    """Cache Snowflake Core Root client across Streamlit reruns."""
    return Root(_session)


def search_travel_docs(
    root: Root,
    query: str,
    db_name: str,
    schema_name: str,
    service_name: str,
    category: str = "All",
    top_k: int = 4,
) -> list[dict]:
    """Query the Cortex Search Service with optional category filtering."""
    search_service = (
        root.databases[db_name]
        .schemas[schema_name]
        .cortex_search_services[service_name]
    )

    search_params = {
        "query": query,
        "columns": ["DOC_ID", "TITLE", "CATEGORY", "SOURCE_FILE", "CONTENT_CHUNK"],
        "limit": top_k,
    }
    if category and category != "All":
        search_params["filter"] = {"@eq": {"CATEGORY": category}}

    response = search_service.search(**search_params)
    return response.results or []


def build_rag_prompt(
    user_question: str,
    retrieved_docs: list[dict],
    chat_history: list[dict],
) -> str:
    """Build a grounded prompt from retrieved policy/itinerary chunks and recent chat turns."""
    context_sections = []
    for idx, doc in enumerate(retrieved_docs, start=1):
        title = doc.get("TITLE", "Horizon Voyages Policy Manual")
        doc_id = doc.get("DOC_ID", "N/A")
        category = doc.get("CATEGORY", "General")
        chunk = doc.get("CONTENT_CHUNK", "")
        context_sections.append(
            f"[Source {idx} | {title} | ID: {doc_id} | Category: {category}]\n{chunk}"
        )

    context_text = (
        "\n\n".join(context_sections)
        if context_sections
        else "No relevant travel policy or itinerary passages were retrieved."
    )

    history_lines = [
        f"{msg['role'].upper()}: {msg['content']}"
        for msg in chat_history[-4:]
        if msg.get("content")
    ]
    history_text = "\n".join(history_lines) if history_lines else "None"

    return f"""You are the official travel concierge assistant for Horizon Voyages.
Answer the traveler's question using ONLY the provided Context Documents.
Rules:
1. Rely strictly on facts stated in the Context Documents. Do not guess or invent policies, fees, dates, or perks.
2. If the Context Documents do not contain enough information to answer accurately, clearly state that the detail is not in the current policy manual and recommend contacting a Horizon Voyages advisor.
3. Cite supporting passages inline using [Source 1], [Source 2], etc.

Recent Conversation:
{history_text}

Context Documents:
{context_text}

Traveler Question:
{user_question}

Response:"""


def generate_answer(
    session: Session,
    model_name: str,
    prompt: str,
) -> str:
    """Invoke Snowflake Cortex LLM completion and normalize string/JSON output."""
    safe_model = model_name.replace("'", "''")
    safe_prompt = prompt.replace("'", "''")
    sql = f"SELECT SNOWFLAKE.CORTEX.COMPLETE('{safe_model}', '{safe_prompt}') AS ANSWER"
    rows = session.sql(sql).collect()
    if not rows:
        return "I could not generate a response right now. Please try again."

    raw = rows[0]["ANSWER"]
    if isinstance(raw, str):
        try:
            parsed = json.loads(raw)
            if isinstance(parsed, dict) and "response" in parsed:
                return str(parsed["response"])
        except json.JSONDecodeError:
            pass
    return str(raw)


def render_sources(sources: list[dict]) -> None:
    """Display retrieved chunks inside an expandable panel."""
    with st.expander("Retrieved Travel Policy & Guide Sources", expanded=False):
        for i, src in enumerate(sources, start=1):
            st.markdown(
                f"**[Source {i}] {src.get('TITLE', 'Untitled')}** "
                f"— `{src.get('DOC_ID', '')}` | `{src.get('CATEGORY', '')}` | `{src.get('SOURCE_FILE', '')}`"
            )
            st.text(src.get("CONTENT_CHUNK", ""))


def main() -> None:
    st.title("✈️ Horizon Voyages — Travel RAG Chatbot")
    st.caption(
        "Grounded in Snowflake Cortex Search over Horizon Voyages booking rules, "
        "CFAR protection, cruise guidelines, Kyoto & Nara itineraries, and Voyager loyalty tiers."
    )

    session = get_snowflake_session()
    root = get_cortex_root(session)

    with st.sidebar:
        st.header("Cortex Configuration")
        db_name = st.text_input("Database", value=DEFAULT_DB)
        schema_name = st.text_input("Schema", value=DEFAULT_SCHEMA)
        service_name = st.text_input("Cortex Search Service", value=DEFAULT_SERVICE)
        category = st.selectbox(
            "Category Filter",
            options=["All", "Policies", "Cruises", "Itineraries", "Loyalty"],
            index=0,
        )
        model_name = st.selectbox("Cortex Model", options=DEFAULT_MODELS, index=0)
        top_k = st.slider("Top-K Chunks", min_value=1, max_value=8, value=4)
        show_sources = st.checkbox("Show Retrieved Sources", value=True)

        if st.button("Clear Conversation", use_container_width=True):
            st.session_state.messages = []
            st.rerun()

    if "messages" not in st.session_state:
        st.session_state.messages = [
            {
                "role": "assistant",
                "content": (
                    "Hello! I can help with Horizon Voyages modification and cancellation windows, "
                    "CFAR protection, Mediterranean cruise rules, the 5-day Kyoto & Nara autumn itinerary, "
                    "and Voyager loyalty benefits."
                ),
                "sources": [],
            }
        ]

    for message in st.session_state.messages:
        with st.chat_message(message["role"]):
            st.markdown(message["content"])
            if show_sources and message.get("sources"):
                render_sources(message["sources"])

    prompt_input = st.chat_input("Ask about cancellations, cruises, Kyoto rail tips, or Voyager Gold perks...")
    if prompt_input:
        st.session_state.messages.append(
            {"role": "user", "content": prompt_input, "sources": []}
        )
        with st.chat_message("user"):
            st.markdown(prompt_input)

        with st.chat_message("assistant"):
            with st.spinner("Searching travel documents and generating response..."):
                retrieved_docs = search_travel_docs(
                    root=root,
                    query=prompt_input,
                    db_name=db_name.strip(),
                    schema_name=schema_name.strip(),
                    service_name=service_name.strip(),
                    category=category,
                    top_k=top_k,
                )
                rag_prompt = build_rag_prompt(
                    user_question=prompt_input,
                    retrieved_docs=retrieved_docs,
                    chat_history=st.session_state.messages[:-1],
                )
                answer = generate_answer(
                    session=session,
                    model_name=model_name,
                    prompt=rag_prompt,
                )

            st.markdown(answer)
            if show_sources and retrieved_docs:
                render_sources(retrieved_docs)

        st.session_state.messages.append(
            {"role": "assistant", "content": answer, "sources": retrieved_docs}
        )


if __name__ == "__main__":
    main()
