"""Train a local nearest-neighbor text classifier. Print browser model as JS."""
import json
from pathlib import Path
from sklearn.feature_extraction.text import TfidfVectorizer

root = Path(__file__).resolve().parents[1]
examples = json.loads((root / "docs/supply_chain_training_seed.json").read_text())["examples"]
extra = {
    "overall": ["Overall late delivery rate", "What percentage of shipments are late", "How many deliveries are delayed"],
    "shipping_mode_delay": ["Why are First Class and Second Class shipments delayed so frequently", "Late delivery rate by shipping mode", "Compare shipping modes by delay rate"],
    "payment_delay": ["Which payment processing bottlenecks are causing the highest delivery delays", "Late delivery rates by payment status", "Payment review and pending payment delays"],
    "late_delivery_prediction": ["Can we predict late deliveries before fulfillment and alert operations teams", "Predict late delivery risk", "Can we forecast shipment delays"],
    "profit_at_risk": ["Profit at risk from late deliveries", "Total profit on delayed orders", "Profit from late shipments"],
    "delay_segments": ["Highest delay rates by region", "Which department has the highest late delivery rate", "Regional delivery delays"],
    "seasonal_delay": ["Late delivery rate by month", "Peak months for shipping delays", "Monthly delivery delays"],
    "actions": ["How can we reduce delivery delays", "What operational actions could reduce late deliveries", "Recommend actions to improve on time delivery"],
}
pairs = [(e["text"], e["answer_key"]) for e in examples]
pairs.extend((q, key) for key, questions in extra.items() for q in questions)
vectorizer = TfidfVectorizer(token_pattern=r"(?u)\b[a-z]+\b")
vectors = vectorizer.fit_transform(q for q, _ in pairs)
terms = vectorizer.get_feature_names_out()
model = {
    "idf": dict(zip(terms, vectorizer.idf_.round(6))),
    "samples": [[key, {terms[i]: round(float(w), 6) for i, w in zip(row.indices, row.data)}]
                for (_, key), row in zip(pairs, vectors)]
}
print("window.supplyIntentModel = " + json.dumps(model, indent=1, sort_keys=True) + ";")
