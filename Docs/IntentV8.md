# Evermind V8 transaction selection

## Protocol before training

**Primary outcome** is an exact proposal on new blind English expense messages. The target is 98% for each of precision, recall, accuracy and F1, with 99% as a stretch goal. A proposal requires a personal expense with one identified item or service, one exact personal numeric total and eligibility for verification. A wrong proposal loses credit on both precision and recall. Keep abstentions, empty fields, held positives and false referrals in the denominators. Report separately how well the system detects a payment, chooses a reason, finds the exact source fields, and decides eligibility. Preserve V7's definitions, including the restriction to one payment. Compare original intent, eligible decisions, extracted fields, and earlier public and Swift fixtures only where the corresponding labels exist. No ledger writes.

### Design and partitioning

Train a joint selector over candidate items and amount roles, including the option to leave any field empty. Test whether learned evidence about boundaries and context improves on V7's first choice. Train a separate verifier that can distinguish somebody else's purchase, non-payments and reports needing clarification from a reviewable expense. Use English training examples with competing entities, uncertainty, mixed actions and personal versus group payments. All output fields must point back to the current input. No vendor, commodity, country or currency lookup rules. Use in-house code and the Python standard library.

Start from frozen V7. Reserve the new blind examples before fitting the final candidate. Check IDs, canonical strings, token signatures and masked numbers against prior inputs. Keep development, blind and earlier tests outside all training, including vocabulary building. Fit second-stage models using independent or out-of-fold candidates so the training labels of the same examples cannot leak into the ranker via first-stage scores. Select operating points only on development data. Count upstream errors in downstream decisions. Use the largest shortfall from 98% across precision, recall and accuracy as the principal selection criterion, followed by total shortfall. Include strict proposal quality when selecting verification settings. No post-test threshold changes.

### Interpretation

Freeze the model, recipe and scoring rules in Git before blind evaluation. Replay the earlier operating points and include V7 as the first native field baseline. Include paired gains and losses, component comparisons at fixed settings, and the original development views, reporting overlap. Evaluate separately on any usable new human-authored source. A public historical corpus is a domain shift check. Neither AI-authored messages nor archival fragments establish accuracy on prospective Evermind users. Keep all failures and document missing supervision.
