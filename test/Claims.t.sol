// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {SeatTest} from "./support/SeatTest.sol";
import {Trees} from "./support/Trees.sol";
import {Sepolia} from "../script/Sepolia.sol";
import {DatMerkleHomecoming} from "../src/DatMerkleHomecoming.sol";
import {DatRegistry} from "../src/DatRegistry.sol";

contract ClaimsTest is SeatTest {
    function test_PublishedHolderProofsMintOncePerPool() public {
        // Public vectors from testdata/sepolia.json, passed directly to the deployed verifier.
        bytes32[] memory a = new bytes32[](2);
        a[0] = 0x659fa5d2d2fcd84ea35a076f40cddc9e7d5ee31679246544aaea5f2318249f41;
        a[1] = 0x4cf5e02db29c23c00ad0d4b4a6d36cde770ad3165d7f98d7423a07cf7f29b226;
        bytes32[] memory b = new bytes32[](2);
        b[0] = 0x5c037c8988d82868cacbe1241ed7d569195a3187b0e51a9ab73264c2dd8a8ddc;
        b[1] = 0xc1a60e25b06a07b217c7f42e988728388d3c09c4387f27d3b918b6c61cee0bcb;

        vm.startPrank(HOLDER);
        vm.expectEmit(address(registry));
        emit IERC721.Transfer(address(0), HOLDER, 61);
        vm.expectEmit(address(home));
        emit DatMerkleHomecoming.SeatClaimed(HOLDER, 61, DatRegistry.Pool.Individual);
        assertEq(home.claimIndividual(a), 61);
        assertTrue(home.claimedIndividual(HOLDER));
        assertFalse(home.claimedOrg(HOLDER));
        assertEq(uint256(registry.poolOf(61)), uint256(DatRegistry.Pool.Individual));
        checkSupply(1, 0, 0);
        vm.expectRevert(DatMerkleHomecoming.AlreadyClaimed.selector);
        home.claimIndividual(a);

        assertEq(home.claimOrg(b), 62);
        assertTrue(home.claimedOrg(HOLDER));
        assertEq(uint256(registry.poolOf(62)), uint256(DatRegistry.Pool.Organisation));
        assertEq(registry.balanceOf(HOLDER), 62);
        vm.expectRevert(DatMerkleHomecoming.AlreadyClaimed.selector);
        home.claimOrg(b);
        vm.stopPrank();
        checkSupply(1, 1, 0);
    }

    function test_AllFourLeavesInEachTree() public {
        assertEq(Trees.fixture(false)[1], Sepolia.INDIVIDUALS);
        assertEq(Trees.fixture(true)[1], Sepolia.ORGS);
        for (uint256 i; i < 4; ++i) {
            address org = Trees.account(true, i);
            address individual = Trees.account(false, i);
            assertEq(registry.ownerOf(claim(true, i)), org);
            assertTrue(home.claimedOrg(org));
            assertFalse(home.claimedIndividual(org));
            assertEq(registry.ownerOf(claim(false, i)), individual);
            assertTrue(home.claimedIndividual(individual));
            if (i != 0) assertFalse(home.claimedOrg(individual));
        }
        checkSupply(4, 4, 0);
    }

    function test_WrongRootTruncatedTamperedAndEmptyProofs() public {
        bytes32[] memory a = Trees.proof(Trees.fixture(false), 0);
        bytes32[] memory b = Trees.proof(Trees.fixture(true), 0);
        vm.startPrank(HOLDER);
        vm.expectRevert(DatMerkleHomecoming.InvalidProof.selector);
        home.claimIndividual(b);
        vm.expectRevert(DatMerkleHomecoming.InvalidProof.selector);
        home.claimOrg(a);
        bytes32[] memory short = new bytes32[](1);
        short[0] = a[0];
        vm.expectRevert(DatMerkleHomecoming.InvalidProof.selector);
        home.claimIndividual(short);
        b[1] ^= bytes32(uint256(1));
        vm.expectRevert(DatMerkleHomecoming.InvalidProof.selector);
        home.claimOrg(b);
        vm.expectRevert(DatMerkleHomecoming.InvalidProof.selector);
        home.claimOrg(new bytes32[](0));
        vm.stopPrank();

        assertFalse(home.claimedIndividual(HOLDER));
        assertFalse(home.claimedOrg(HOLDER));
        checkSupply(0, 0, 0);
        assertEq(claim(false, 0), 61);
        assertEq(claim(true, 0), 62);
    }

    function test_BurnDoesNotReleaseClaimOrRecycleId() public {
        uint256 individualId = claim(false, 0);
        uint256 orgId = claim(true, 0);
        vm.startPrank(HOLDER);
        registry.exitSeat(1);
        registry.exitSeat(individualId);
        registry.exitSeat(orgId);
        vm.stopPrank();
        checkSupply(1, 1, 3);
        vm.expectRevert(DatMerkleHomecoming.AlreadyClaimed.selector);
        claim(false, 0);
        vm.expectRevert(DatMerkleHomecoming.AlreadyClaimed.selector);
        claim(true, 0);
        assertEq(claim(true, 1), 63);
        checkSupply(1, 2, 3);
    }

    function test_MintRevertRollsBackBothClaims() public {
        bytes memory failure = abi.encodeWithSelector(DatRegistry.SeatLimitReached.selector);
        vm.mockCallRevert(address(registry), DatRegistry.mintSeat.selector, failure);
        vm.expectRevert(failure);
        claim(false, 0);
        vm.expectRevert(failure);
        claim(true, 0);
        vm.clearMockedCalls();
        assertFalse(home.claimedIndividual(HOLDER));
        assertFalse(home.claimedOrg(HOLDER));
        checkSupply(0, 0, 0);
        assertEq(claim(true, 0), 61);
        assertEq(claim(false, 0), 62);
        checkSupply(1, 1, 0);
    }

    function testFuzz_CopiedProofIsBoundToSender(address other) public {
        vm.assume(other != HOLDER);
        bytes32[] memory a = Trees.proof(Trees.fixture(false), 0);
        bytes32[] memory b = Trees.proof(Trees.fixture(true), 0);
        vm.startPrank(other);
        vm.expectRevert(DatMerkleHomecoming.InvalidProof.selector);
        home.claimIndividual(a);
        vm.expectRevert(DatMerkleHomecoming.InvalidProof.selector);
        home.claimOrg(b);
        vm.stopPrank();
        assertFalse(home.claimedIndividual(other));
        assertFalse(home.claimedOrg(other));
        checkSupply(0, 0, 0);
    }
}

contract LeafEncodingTest is SeatTest {
    function testFuzz_PackedSingleHashOnly(address wallet) public {
        vm.assume(wallet != address(0));
        bytes32 single = keccak256(bytes.concat(bytes20(wallet)));
        bytes32 padded = keccak256(abi.encode(wallet));
        bytes32 doubleHash = keccak256(abi.encode(single));
        bytes32[] memory proof = new bytes32[](0);
        DatMerkleHomecoming invalid = new DatMerkleHomecoming(padded, doubleHash, HOLDER);
        vm.startPrank(wallet);
        vm.expectRevert(DatMerkleHomecoming.InvalidProof.selector);
        invalid.claimIndividual(proof);
        vm.expectRevert(DatMerkleHomecoming.InvalidProof.selector);
        invalid.claimOrg(proof);
        vm.stopPrank();

        DatMerkleHomecoming valid = new DatMerkleHomecoming(single, Sepolia.ORGS, HOLDER);
        vm.prank(wallet);
        uint256 id = valid.claimIndividual(proof);
        assertEq(valid.registry().ownerOf(id), wallet);
        assertTrue(valid.claimedIndividual(wallet));
        assertFalse(valid.claimedOrg(wallet));
    }
}
