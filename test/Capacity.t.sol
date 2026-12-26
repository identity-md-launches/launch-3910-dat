// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {SeatTest} from "./support/SeatTest.sol";
import {Trees} from "./support/Trees.sol";
import {DatMerkleHomecoming} from "../src/DatMerkleHomecoming.sol";
import {DatRegistry} from "../src/DatRegistry.sol";

/// @dev Exercise the real quotas and counters with 11-sibling proofs. No storage manipulation.
contract CapacityTest is SeatTest {
    uint256 private constant CAP = 1470;

    struct Allowlist {
        address[] accounts;
        bytes32[] nodes;
    }

    function setUp() public override {
        // Each ordering deploys with its own full-size trees.
    }

    function _allowlist(bool org) private pure returns (Allowlist memory list) {
        list.accounts = new address[](2048);
        for (uint256 i; i < list.accounts.length; ++i) {
            list.accounts[i] = Trees.account(org, i);
        }
        list.nodes = Trees.build(list.accounts);
    }

    function test_IndividualsFillFirst() public {
        _exerciseCaps(false);
    }

    function test_OrganisationsFillFirst() public {
        _exerciseCaps(true);
    }

    function _exerciseCaps(bool orgFirst) private {
        Allowlist memory a = _allowlist(false);
        Allowlist memory b = _allowlist(true);
        home = new DatMerkleHomecoming(a.nodes[1], b.nodes[1], HOLDER);
        registry = home.registry();
        _fill(orgFirst ? b : a, orgFirst, 60);
        checkSupply(orgFirst ? 0 : CAP, orgFirst ? CAP : 0, 0);

        // An exit from the exhausted pool must not let a fresh eligible claimant in.
        vm.prank(HOLDER);
        registry.exitSeat(61);
        _rejectOverflow(orgFirst ? b : a, orgFirst);
        _fill(orgFirst ? a : b, !orgFirst, 60 + CAP);
        _rejectOverflow(a, false);
        _rejectOverflow(b, true);

        assertEq(registry.balanceOf(HOLDER), 61);
        assertEq(registry.ownerOf(3000), (orgFirst ? a : b).accounts[CAP - 1]);
        checkSupply(CAP, CAP, 1);
        // Defense in depth even if called by the immutable minter at the issuance limit.
        vm.prank(address(home));
        vm.expectRevert(DatRegistry.SeatLimitReached.selector);
        registry.mintSeat(HOLDER, DatRegistry.Pool.Individual);
        checkSupply(CAP, CAP, 1);
    }

    function _fill(Allowlist memory list, bool org, uint256 offset) private {
        for (uint256 i; i < CAP; ++i) {
            bytes32[] memory proof = Trees.proof(list.nodes, i);
            vm.prank(list.accounts[i]);
            uint256 id = org ? home.claimOrg(proof) : home.claimIndividual(proof);
            assertEq(id, offset + i + 1);
            assertEq(registry.ownerOf(id), list.accounts[i]);
        }
        _rejectOverflow(list, org);
    }

    function _rejectOverflow(Allowlist memory list, bool org) private {
        address next = list.accounts[CAP];
        bytes32[] memory proof = Trees.proof(list.nodes, CAP);
        vm.prank(next);
        vm.expectRevert(DatMerkleHomecoming.PoolFull.selector);
        if (org) home.claimOrg(proof);
        else home.claimIndividual(proof);
        assertFalse(org ? home.claimedOrg(next) : home.claimedIndividual(next));
        assertEq(registry.balanceOf(next), 0);
    }
}
