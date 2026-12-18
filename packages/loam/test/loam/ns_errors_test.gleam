import gleam/option.{None, Some}
import loam/ns
import loam/ns_errors

// One test per record-side problem: the roadmap names some classes directly
// (name mismatch → Unauthorized; expired, seq regression, token fork →
// Stale); the rest are the mapping choices, and a test is where each choice
// is recorded. The last test carries the rule the taxonomy exists for:
// authority failures never fall through.

pub fn name_mismatch_is_unauthorized_test() {
  assert ns_errors.classify(ns.NameMismatch) == ns_errors.Unauthorized
}

pub fn expiry_is_stale_test() {
  assert ns_errors.classify(ns.Expired)
    == ns_errors.Stale(Some(ns_errors.Expired))
}

pub fn seq_regression_is_stale_test() {
  // From a bare problem the seq facts are gone: the class alone. The
  // resolver attaches Rollback(seen, offered) where it saw both records.
  assert ns_errors.classify(ns.SeqRegression) == ns_errors.Stale(None)
}

pub fn token_fork_is_stale_test() {
  assert ns_errors.classify(ns.TokenFork("1.0.0"))
    == ns_errors.Stale(Some(ns_errors.TokenFork))
}

pub fn same_seq_fork_is_stale_test() {
  assert ns_errors.classify(ns.Fork) == ns_errors.Stale(Some(ns_errors.Fork))
}

pub fn broken_chain_is_stale_test() {
  // The fork shape in the prev link: rollback family, hard fail.
  assert ns_errors.classify(ns.BrokenChain)
    == ns_errors.Stale(Some(ns_errors.BrokenChain))
}

pub fn unannounced_key_change_is_unauthorized_test() {
  assert ns_errors.classify(ns.KeyChangeWithoutCommitment)
    == ns_errors.Unauthorized
}

pub fn hostile_name_is_unauthorized_test() {
  assert ns_errors.classify(ns.BadName("a/b")) == ns_errors.Unauthorized
}

pub fn wrong_spec_is_corrupt_test() {
  assert ns_errors.classify(ns.WrongSpec("eyg/pkg/1")) == ns_errors.Corrupt
}

pub fn unknown_latest_token_is_corrupt_test() {
  assert ns_errors.classify(ns.LatestUnknown("9.9.9")) == ns_errors.Corrupt
}

pub fn empty_releases_is_corrupt_test() {
  assert ns_errors.classify(ns.NoReleases) == ns_errors.Corrupt
}

pub fn authority_failures_never_fall_through_test() {
  assert ns_errors.authority_failure(ns_errors.Unauthorized)
  assert ns_errors.authority_failure(ns_errors.KeyMismatch)
  assert ns_errors.authority_failure(ns_errors.Stale(None))
  assert !ns_errors.authority_failure(ns_errors.Transient)
  assert !ns_errors.authority_failure(ns_errors.Absent)
  assert !ns_errors.authority_failure(ns_errors.Corrupt)
}
