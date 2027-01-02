#!/usr/bin/env bash
# Portable checks for a conversational expense checkpoint. No Xcode or
# Apple Intelligence access is needed. Run on Linux or macOS with Swift 6.
set -euo pipefail
cd "$(dirname "$0")/.."

case "$*" in
  "") mode=quick ;;
  --full) mode=full ;;
  *) echo "Usage: bash Scripts/check-conversation.sh [--full]" >&2; exit 2 ;;
esac
unset EVERMIND_RUN_INTERPRETATION_PROBE EVERMIND_RUN_EVALUATION
swift --version
python3 -BS Docs/Canvas/src/build.py --check
python3 -BS Scripts/check-v13.py
swiftc -frontend -parse Evermind/EvermindApp.swift Evermind/Interface/*.swift EvermindUITests/*.swift SumriseWidget/*.swift
log=$(mktemp)
trap 'rm -f "$log"' EXIT
suites=(
  ChatHistoryTests FrozenAnswerTests ExpenseEditHistoryTests ConversationDraftTests
  ConversationParserTests ConversationStoreTests ExpenseSuggestionTests V13SuggestionTests
  V13DraftTests V13RuntimeTests ProposalIntegrityTests MoneyTests HeaderTests SpendingFilterTests
  QuestionDateTests ConversationalRetrievalTests SpendingAnalysisTests RetrievalDialogueTests
  JournalArchiveTests JournalLockTests BackupVerificationTests StorageTests PendingDetailsTests
  JournalShortcutTests SessionTests JournalSafetyTests JournalSessionRecoveryTests
  JournalLanguageRegressionTests ArchiveIntegrityTests JournalInteractionTests
  ExpenseCategoryTests CategorySpendingTests ElectricityQuantityTests EntryHistoryPresentationTests
  JournalIntentTests JournalSwipeTests WeekdayDialTests ShopEntryTests ShopPriceTests ShopStorageTests
  GroceryRecallTests QuantityReminderTests BackupMergeTests SpendingTrendsTests DaybookPeriodTests
  JournalReviewTests DaybookRidgeTests AlpineProfileTests
)
if [[ $mode == quick ]]; then
  filter=$(IFS='|'; echo "${suites[*]}")
  swift test --filter "$filter|testConfirmationFirstConversation|testNoExpenseDraftOnPreviouslyLabeledNonPurchases" 2>&1 | tee "$log"
else
  swift test 2>&1 | tee "$log"
fi
# A filter typo or missing SQLite module can otherwise lead to a green empty run.
for suite in "${suites[@]}"; do
  if ! grep -q "Test Suite '$suite' passed" "$log"; then
    echo "Missing passing suite $suite" >&2
    exit 1
  fi
done
grep -q 'testNoExpenseDraftOnPreviouslyLabeledNonPurchases.*passed' "$log"
grep '^Confirmation pilot messages=144 ' "$log"
for dataset in Development Fresh Holdout Unfamiliar Locked; do
  grep "^Retrieval${dataset} all n=" "$log"
done
if [[ $mode == full ]]; then
  python3 -BS Scripts/export-v13.py --check
  python3 -B -m unittest discover -s Tests -q
  python3 -BS -m unittest discover -s Intelligence -q
  for name in train evaluate v2_train v2_evaluate; do
    python3 -BS "Intelligence/$name.py" --check
  done
  bash Scripts/evaluate.sh --controls
fi
echo "Portable $mode checks passed. SwiftUI was syntax checked only."
