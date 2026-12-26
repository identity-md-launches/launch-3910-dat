# Pre-launch review

I reviewed the two application contracts, the shared terms, the imported ERC-721 update paths and Merkle verifier, the generated fixtures and the local deployment rehearsal. I found no reproducible bypass of a requested control in the deployed pair. This is the implementer's review. IdentityMD's independent contributor must still review the final source and launch parameters. No live factory transaction, claimant signature or explorer verification was performed.

## Results

Foundry 1.8.3 and Solidity 0.8.26 produced the following local results. The [README](README.md) includes the build commands and seed.

| Check | Result |
| --- | --- |
| Clean offline compilation, formatting, fixture regeneration check | Passed |
| Committed Foundry suite | 30 passed across 11 suites |
| Extended fuzzing with the specified seed | All five fuzz tests passed 10,000 runs each |
| Local deployment and runtime inspection | Homecoming 1,991 bytes, registry 8,532 bytes. Both passed the supplied reachable-opcode scan with local constructor data. |
| Metadata gas report | Maximum 92,020 gas inside `tokenURI` across the metadata suite. The long-history test measured 97,742 gas including the external call and return data. Its regression bound is 500,000. |
| Coverage with optimizations disabled | 89/89 source and rehearsal lines, 106/107 statements, 15/16 branches. The uncredited branch is in the abstract holder check. Both constructors have explicit wrong-holder revert tests. |

For the longer run, append `--match-test 'testFuzz_' --fuzz-runs 10000` to the seeded test command. I also inspected method selectors and storage layouts with `forge inspect`. Slither and Mythril were unavailable locally. These checks do not cover the service's actual factory, final salts, attestations, or operation of an external wallet.

## Checks by trust boundary

- **Deployment.** [Deployment tests](test/Deployment.t.sol) exercised CREATE2 and checked the first child address, both immutable links, the exact beneficiary, every Zeroth ID, both roots and all quotas. The factory gains no permissions. The accepted collection is the child returned by Homecoming. A separately deployed registry can name a different minter and must never be presented as the bound registry.
- **Claim authorization.** [Claim tests](test/Claims.t.sol) use the published wallet proofs and a separate Solidity tree builder. Wrong callers, roots, encodings, modified and truncated paths fail. Only the two public claim methods can reach Homecoming's issuance path. The compiled layout has separate mapping base slots 0 and 1 and counter slots 2 and 3. A proof binds an address, with no chain or contract domain in the specified leaf. Reusing roots on another deployment would repeat eligibility there.
- **Atomicity.** [Interaction tests](test/Interactions.t.sol) instrument the mint boundary in the local EVM. Each corresponding flag and counter is set before entry. A revert rolls back the entire operation. An unmodified registry never calls a claimant, including a wallet with a rejecting receiver hook. There is no arbitrary recipient, payment path, fallback or withdrawal.
- **Conservation.** [Capacity tests](test/Capacity.t.sol) use two 2,048-leaf lists and fill the actual 1,470-seat caps in both orders. A fresh eligible claimant fails at capacity, including after a burn. The [sequence model](test/Conservation.t.sol) independently tracks issued IDs, exits, anchor counts, balances and claim flags over 32 actions per run. No exit decrements a lifetime counter.
- **Seat rights.** [Registry tests](test/Registry.t.sol) cover transfers including self-transfer and both safe overloads, an attempted zero-address transfer, approved parties, replay after exit, missing IDs and byte limits. Even an approved operator cannot append or burn. Whoever controls an eligible wallet controls its seat. A wallet contract needs the ability to call the registry itself to exit.
- **Data handling.** [Metadata tests](test/Metadata.t.sol) parse JSON, decode and re-encode the SVG and check the pool and ID. Input containing invalid UTF-8, quotes, markup and control bytes affects only the count and digest in metadata. A 64-entry history of 256-byte pointers exercises bounded reads. Each append adds permanent public state at the holder's expense.

## Foundry lint review

The build leaves the following diagnostics visible for review.

| Diagnostic | Assessment |
| --- | --- |
| `missing-zero-check` | The shared constructor rejects every address except the exact nonzero Sepolia wallet. |
| `unsafe-oz-erc721-mint` | The 60 initial mints have a fixed recipient. All other recipients request their own mint. Omitting receiver callbacks is deliberate and avoids delegating execution to a wallet. |
| `reentrancy-events` | Creation and claim events follow trusted registry creation or mint. Neither path calls the beneficiary. The ID returned by mint must agree with the updated lifetime count. |
| `require-revert-in-loop` | The soulbound guard in `_update` also runs in the fixed 60-seat constructor loop. All IDs there start unowned. Any unexpected conflict must abort deployment atomically. |
