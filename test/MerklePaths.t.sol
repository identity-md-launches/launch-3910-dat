// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {DatMerkleHomecoming} from "../src/DatMerkleHomecoming.sol";
import {DatRegistry} from "../src/DatRegistry.sol";
import {SeatTest} from "./support/SeatTest.sol";
import {Trees} from "./support/Trees.sol";

contract MerklePathsTest is SeatTest {
    // Model an allowlist with a duplicate wallet in opposite subtrees. The two
    // independent proofs represent a single right in each pool.
    function _tree(bool org) private pure returns (bytes32[] memory) {
        address[] memory wallets = new address[](8);
        for (uint256 i; i < 7; ++i) {
            wallets[i] = Trees.account(org, i);
        }
        wallets[7] = HOLDER;
        return Trees.build(wallets);
    }

    function setUp() public override {
        home = new DatMerkleHomecoming(_tree(false)[1], _tree(true)[1], HOLDER);
        registry = home.registry();
    }

    function _submit(bool org, bytes32[] memory proof) private returns (uint256) {
        return org ? home.claimOrg(proof) : home.claimIndividual(proof);
    }

    function test_DifferentPathsToSameWalletCannotMultiplyRightsEvenAfterExit() public {
        bytes32[] memory a = _tree(false);
        bytes32[] memory b = _tree(true);
        bytes32[] memory aFirst = Trees.proof(a, 0);
        bytes32[] memory aLast = Trees.proof(a, 7);
        bytes32[] memory bFirst = Trees.proof(b, 0);
        bytes32[] memory bLast = Trees.proof(b, 7);
        assertNotEq(aFirst[0], aLast[0]);
        assertNotEq(bFirst[0], bLast[0]);

        vm.startPrank(HOLDER);
        assertEq(home.claimOrg(bLast), 61);
        vm.expectRevert(DatMerkleHomecoming.AlreadyClaimed.selector);
        home.claimOrg(bFirst);
        registry.exitSeat(61);
        assertEq(home.claimIndividual(aFirst), 62);
        registry.exitSeat(62);
        vm.expectRevert(DatMerkleHomecoming.AlreadyClaimed.selector);
        home.claimIndividual(aLast);
        vm.expectRevert(DatMerkleHomecoming.AlreadyClaimed.selector);
        home.claimOrg(bFirst);
        vm.stopPrank();

        assertTrue(home.claimedIndividual(HOLDER));
        assertTrue(home.claimedOrg(HOLDER));
        assertEq(registry.balanceOf(HOLDER), 60);
        checkSupply(1, 1, 2);
    }

    /// forge-config: default.fuzz.runs = 1000
    function testFuzz_VerifierRequiresEverySiblingAndConsumesTheWholeProof(
        bool org,
        uint8 leaf,
        uint8 level,
        uint8 bit,
        bytes32 suffix
    ) public {
        uint256 index = leaf % 8;
        address wallet = index == 7 ? HOLDER : Trees.account(org, index);
        bytes32[] memory proof = Trees.proof(_tree(org), index);
        bytes32[] memory extended = new bytes32[](proof.length + 1);
        for (uint256 i; i < proof.length; ++i) {
            extended[i] = proof[i];
        }
        extended[proof.length] = suffix;

        vm.startPrank(wallet);
        // A correct intermediate hash cannot authorize a longer path.
        vm.expectRevert(DatMerkleHomecoming.InvalidProof.selector);
        _submit(org, extended);
        uint256 changed = level % proof.length;
        proof[changed] ^= bytes32(uint256(1) << bit);
        vm.expectRevert(DatMerkleHomecoming.InvalidProof.selector);
        _submit(org, proof);
        assertFalse(home.claimedIndividual(wallet));
        assertFalse(home.claimedOrg(wallet));
        checkSupply(0, 0, 0);

        proof[changed] = extended[changed];
        DatRegistry.Pool pool = org ? DatRegistry.Pool.Organisation : DatRegistry.Pool.Individual;
        vm.expectEmit(address(home));
        emit DatMerkleHomecoming.SeatClaimed(wallet, 61, pool);
        assertEq(_submit(org, proof), 61);
        vm.stopPrank();
        assertEq(registry.ownerOf(61), wallet);
        assertEq(uint256(registry.poolOf(61)), uint256(pool));
        assertEq(home.claimedOrg(wallet), org);
        assertEq(home.claimedIndividual(wallet), !org);
        checkSupply(org ? 0 : 1, org ? 1 : 0, 0);
    }
}
