"""In-process nearest-neighbor classifier. Private examples live for one request."""

import math
import re
from collections import Counter
from difflib import SequenceMatcher

from sqlalchemy import text

from expense_ledgers import LEDGER_SQL, ledger_name, topics

# Short example documents for cold starts. These are training examples, not
# shared ledgers. Private topic names and past purchases can supply any label.
_SEEDS = {
    "Car Fuel": "petrol|gasoline|diesel|fuel|refuelling|refuel|cng|fuel pump|tank refill",
    "Travel": "train|bus|metro|uber|ola|cab|taxi|flight|airfare|hotel|railway|auto rickshaw|toll|parking",
    "Food": "tea|coffee|chai|breakfast|lunch|dinner|restaurant|snacks|pizza|cafe|swiggy|zomato|meal|takeaway",
    "Groceries": "groceries|grocery|vegetables|fruit|milk|bread|supermarket|rice|eggs|market vegetables",
    "Healthcare": "hospital|doctor|medicine|pharmacy|dentist|medicines|medical|clinic|checkup",
    "Utilities": "electricity|electric bill|power bill|water bill|broadband|wifi|internet|phone bill|mobile recharge",
    "Rent": "house rent|rent|flat rent|apartment rent",
    "Entertainment": "movie|cinema|concert|theatre|netflix|spotify",
    "Education": "tuition|course|school fees|textbooks|college fees",
    "Shopping": "clothes|clothing|shoes|shopping|shirt|jeans",
    "Vehicle Maintenance": "car repair|bike service|car service|tyres|engine oil",
}
_NOISE = frozenset("""
    a an the in on of to and my for with from by at via i we today yesterday just
    rupees rupee rs inr paid pay bought spent spending expense expenses purchase
    transaction payment some this that other miscellaneous money cash upi total
    new did per out all item items morning afternoon evening night costs cost
""".split())


def _words(value):
    return tuple(w for w in re.findall(r"[a-z]+", value.lower()) if w not in _NOISE)


def _features(words):
    # Character trigrams keep nearby spellings close. Exact words dominate.
    features = Counter()
    for word in words:
        features[word] += 3
        padded = "^" + word + "$"
        for i in range(len(word)):
            features["#" + padded[i:i+3]] += 1
    length = math.sqrt(sum(x * x for x in features.values())) or 1
    return {f: weight / length for f, weight in features.items()}


def _similarity(query, example):
    return sum(value * example.get(key, 0) for key, value in query.items())


_EXAMPLES = [
    (topic, _words(sample), _features(_words(sample)))
    for topic, examples in _SEEDS.items()
    for sample in examples.split("|")
]


def _nearest(query, examples):
    features = _features(query)
    scores = {}
    for name, tokens, vector in examples:
        if not tokens:
            continue
        score = _similarity(features, vector)
        if len(tokens) == len(query) == 1 and min(len(tokens[0]), len(query[0])) >= 5:
            spelling = SequenceMatcher(None, query[0], tokens[0]).ratio()
            if spelling >= 0.8:
                score = max(score, spelling)
        scores[name] = max(score, scores.get(name, 0))
    ranked = sorted(scores.items(), key=lambda x: -x[1])
    if not ranked:
        return None, 0
    best, score = ranked[0]
    if len(ranked) > 1 and score - ranked[1][1] < 0.09:
        return None, score
    return best, score


def _personal_examples(db, owner):
    # Use only saved debits. No amounts, pending drafts, transfers or other
    # owners' descriptions enter the model. Never cache this across requests.
    rows = db.execute(text(f"""
        SELECT description, {LEDGER_SQL} AS book
        FROM personal_finance.entries
        WHERE owner_id=:owner AND kind='expense'
          AND category <> ({LEDGER_SQL} || ' / Transfer')
          AND category <> ({LEDGER_SQL} || ' / Opening')
        ORDER BY occurred DESC, entry_id DESC LIMIT 160
    """), {"owner": owner})
    return [(row.book, words, _features(words)) for row in rows
            if (words := _words(row.description))]


def _propose(description, names, history):
    words = _words(description)
    if not words:
        return None

    # A user's own decisions take precedence over general training data.
    past, confidence = _nearest(words, history)
    if confidence >= 0.74:
        return past
    existing, confidence = _nearest(words, names)
    if confidence >= 0.78:
        return existing

    label, confidence = _nearest(words, _EXAMPLES)
    if confidence >= 0.55:
        if not label:
            return None
        # Reuse equivalent private names such as Car Fuel Expense or Fuel.
        match, score = _nearest(_words(label), names)
        if score >= 0.63:
            return match
        related = [name for name, _, vector in names
                   if any(_similarity(vector, sample) >= 0.75
                          for topic, _, sample in _EXAMPLES if topic == label)]
        if related:
            return related[0] if len(related) == 1 else None
        return label

    # Open vocabulary for short purchases outside the seed examples. Never
    # construct a public shortcut or copy an identifier from a payment string.
    if (len(words) <= 3 and re.fullmatch(r"[a-zA-Z -]+", description)
            and not re.match(r"(?:to |from )", description, re.I)
            and not set(words).intersection({"someone", "unknown", "stuff", "something", "misc"})):
        try:
            return ledger_name(" ".join(words))
        except ValueError:
            pass
    return None


def suggest(db, owner, description):
    names = [(name, words, _features(words)) for name in topics(db, owner)
             if (words := _words(name))]
    history = _personal_examples(db, owner)
    parts = re.split(r"\s+(?:and|&)\s+", description, flags=re.I)
    if 2 <= len(parts) <= 4:
        candidates = [_propose(part, names, history) for part in parts]
        distinct = list(dict.fromkeys(name for name in candidates if name))
        if len(distinct) >= 2:
            # One amount cannot supply a split. Offer choices without dividing it.
            return None, distinct

    proposed = _propose(description, names, history)
    alternatives = []
    if re.search(r"\b(?:classes|lessons|tuition)\b", description, re.I):
        broad = _propose("course", names, history)
        if broad and broad != proposed:
            alternatives.append(broad)
    return proposed, alternatives
