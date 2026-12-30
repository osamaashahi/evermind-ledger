// Mirror Intelligence/v9_guard.py without converting the source digits.
function safeAmount(text) {
  if (!singleNumber(text)) return false
  const clean = text.normalize('NFKC')
  const numeric = /\p{Nd}+(?:[.,]\p{Nd}+)*/gu
  const match = numeric.exec(clean)
  const original = text.match(numeric)
  const number = /^(?:[0-9]+(?:[.,][0-9]+)?|[0-9]{1,3}(?:,[0-9]{3})+(?:\.[0-9]+)?|[0-9]{1,3}(?:\.[0-9]{3})+(?:,[0-9]+)?)$/u
  if (!number.test(match[0]) || original?.length !== 1 || original[0] !== match[0]) return false
  const before = clean.slice(0, match.index)
  const after = clean.slice(match.index + match[0].length)
  if (/[_\p{L}\p{M}\p{N}.,]$/u.test(before) || /^[_\p{L}\p{M}\p{N}]|^[.,][.,]/u.test(after)) return false
  function unsafeEdge(chars) {
    for (const c of chars) {
      if (/[\p{White_Space}\u001c-\u001f\p{Sc}]/u.test(c)) continue
      return /[\p{Cf}\p{Pd}+−±∓\/⁄∕%‰‱٪]/u.test(c)
    }
    return false
  }
  return !unsafeEdge(Array.from(before).reverse()) && !unsafeEdge(after)
}
