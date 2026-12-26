# Sovereign Seat on Sepolia

[DatMerkleHomecoming](src/DatMerkleHomecoming.sol) verifies two independent allowlists. It creates [DatRegistry](src/DatRegistry.sol), the soulbound ERC-721 collection, during construction. [SeatTerms](src/SeatTerms.sol) is an abstract base shared by the two contracts.

This is a contracts-only Sepolia build. The collection uses the explicit registry name **Sovereign Seat** and symbol **DATSEAT**. Those fields take precedence over the generic DAT fields and the longer name in the [pinned reference](https://pds.ein.place/drop/launch-20261223/dat-homecoming-spec.md) (SHA-256 `d39a092988c3ffdcab2f4b0711e6e890a4d70456f66fd00ba2dcab3e0213e8a3`). There is no fungible token, pool of funds, fee, treasury, admin, proxy or website.

## Reproduce locally

Use Foundry with solc 0.8.26 available locally. The [configuration](foundry.toml) selects Cancun, 200 optimizer runs and no bytecode metadata hash. The Solidity sources and dependency licenses are in the repository. No installation, network, signer, FFI or filesystem cheatcodes are required. Run from the repository root.

```sh
forge fmt --check
forge build
FOUNDRY_FUZZ_SEED=0x3ee072c2942ce87a038f2364aa67670bb0ddbebce1eeae6d2d1600bff40d61bf forge test
forge test --match-contract MetadataTest --gas-report -vv
python3 script/generate_trees.py --check
forge script script/DeploySepolia.s.sol --chain-id 11155111
```

The [rehearsal](script/DeploySepolia.s.sol) runs in a local EVM and rejects other chain IDs. Its addresses are simulation outputs. IdentityMD's independent review, live factory submission, deployment receipt and explorer verification remain separate launch steps. See [REVIEW.md](REVIEW.md) for the checks run here and the trust boundaries.

## Deployment handoff

Use chain **11155111**, zero ETH and **one factory entry** for `DatMerkleHomecoming`. Its constructor takes these three static ABI words in order.

| Position | Solidity argument | Sepolia value |
| --- | --- | --- |
| 1 | `bytes32 individualsRoot` | `0x0a217e56b26a0739c3c51ad93d9f503c91cb5d79d7b82b5bb4eaeee22ca897a9` |
| 2 | `bytes32 orgsRoot` | `0x474c8eff577974f5adcda984b8dc1710f4c4fa3932112eb7ec66008a9e0712fb` |
| 3 | `address holder` | `0x293a101C65A367263141E0F354f1c6fCD190CEf3` |

Homecoming executes `new DatRegistry(address(this), holder)` as its first creation. The registry mints IDs 1–60 to the named wallet in its constructor. This binds both immutable references atomically without a forward address dependency, external service, initializer or privileged factory role. A second factory entry for the registry would create an unrelated collection. For child source verification, encode the deployed Homecoming address as `minter_` followed by the same `holder`.

Both roots must be nonzero. The holder is checked against the exact address above. All parameters are permanent. Check both distinct test roots against [the generated values](script/Sepolia.sol) before deployment. These four-leaf roots are only for Sepolia verification. They cannot later be replaced with a larger allowlist. A different launch would require new contracts and explicitly approved roots.

## After launch

1. The deployment service records the chain, transaction hash, block and Homecoming address from its confirmed receipt. Obtain the child address from `registry()` and cross-check the `RegistryCreated` log. Verify both sources, constructor arguments and deployed code.
2. At the deployment block check `registry.minter() == address(homecoming)`, both roots and holders, 60 Zeroth mint logs, `balanceOf(holder) == 60`, zero claims and exits, and lifetime and live counts of 60. Neither contract has post-launch settings.
3. Publish the confirmed pair of addresses and [proof file](testdata/sepolia.json) together. The named wallet can exercise one claim in **each** pool using the two proofs at index 0. Only that wallet can perform its live claims. Read the seat ID from `SeatClaimed` or the registry's `Transfer` log, since other claims can change the next ID.
4. Indexers should follow mints and burns, refresh on ERC-4906 `MetadataUpdate`, and reconcile counts at the same block. Wallet owners control anchoring and permanent exit. There is no recovery or reassignment if a wallet becomes inaccessible.

## Proofs and claims

[The generator](script/generate_trees.py) requires Python 3 and Foundry's `cast`. Running it without `--check` regenerates both JSON and Solidity constants. Each list starts with the named wallet. The next three fixture addresses use the low 20 bytes of the Keccak-256 hash of the ASCII label `dat-homecoming/sepolia/{pool}/{i}`, where pool is `individuals` or `orgs` and i is 1, 2 or 3. These are synthetic test leaves without supplied keys. The test roots can authorize at most four addresses per pool even though the contracts enforce the full caps.

- Hash each raw 20-byte address once with Ethereum Keccak-256. The Solidity expression is `keccak256(abi.encodePacked(account))`.
- Keep the listed leaf order and pair adjacent entries. For each pair, hash the concatenation of the smaller then larger 32-byte value. Repeat for the two parents. Proofs contain siblings from leaf to root.
- Find the connected account in `individuals.entries` or `orgs.entries` by address bytes. Pass that entry's `proof` array to `claimIndividual(bytes32[])` or `claimOrg(bytes32[])` respectively, from the listed account with zero value. There is no recipient override. The transaction sender pays network gas.

## Accounting and seat rights

| Pool | Lifetime cap | Allocation |
| --- | ---: | --- |
| Individuals | 1,470 | One per address under `individualsMerkleRoot` |
| Zeroth | 60 | Fixed constructor allocation, never replenished |
| Organisations and IMD BFT / Agent NFT Alpha | 1,470 | One per address under `orgsMerkleRoot` |

Homecoming's `claimedIndividual` and `claimedOrg` flags are independent and permanent. IDs increase in successful mint order across both claim pools. The following equalities include every exit.

```text
homecoming.totalSeatsIssued() = claimedIndividuals() + 60 + claimedOrgs()
                              = registry.totalSeatsIssued() <= 3000
registry.totalSupply()        = registry.totalSeatsIssued() - registry.exitedSeats()
```

- The owner can call `exitSeat(id)` to burn. Exits leave the original allocation, claim flags and ID sequence intact. Approvals are standard ERC-721 records and confer no transfer, anchor or exit authority. Transfers to self also revert.
- The owner can append a DID or `ein:` pointer with `anchorPointer(id, pointer)`. The limit is **256 bytes**. Values are opaque and may be empty, malformed or repeated. The contract makes no identity or content-authenticity assertion. Read entries with `pointers(id, i)` for zero-based indices below `pointerCount(id)`. Entries and logs remain public after exit. Never anchor secrets.
- For a live ID, strip `data:application/json;utf8,` from `tokenURI(id)` and parse JSON. The image alone is Base64-encoded SVG. Metadata exposes the pool, anchor count and latest pointer's Keccak-256 digest (empty before the first anchor). This keeps untrusted bytes out of the document. Burned and unissued IDs have no URI.

## Vendored sources

Only the imported source trees and their licenses are included as ordinary files. The digests below identify the downloaded GitHub tag archives.

| Dependency | Archive SHA-256 |
| --- | --- |
| [OpenZeppelin Contracts v5.4.0](https://github.com/OpenZeppelin/openzeppelin-contracts/tree/v5.4.0) · [MIT](lib/openzeppelin-contracts/LICENSE) | `b89829be48bc501051002191733268a93ef6e238a4bb65d8fd1cbdf3969050d1` |
| [forge-std v1.10.0](https://github.com/foundry-rs/forge-std/tree/v1.10.0) · [MIT](lib/forge-std/LICENSE-MIT) / [Apache-2.0](lib/forge-std/LICENSE-APACHE) | `fb495ebabe25c52b47a5487708cf2f32dd6539f642acad26cc3a7547ebb619f0` |
