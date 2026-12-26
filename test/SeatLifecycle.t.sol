// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Vm} from "forge-std/Vm.sol";
import {stdError} from "forge-std/StdError.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IERC4906} from "@openzeppelin/contracts/interfaces/IERC4906.sol";
import {DatMerkleHomecoming} from "../src/DatMerkleHomecoming.sol";
import {DatRegistry} from "../src/DatRegistry.sol";
import {Sepolia} from "../script/Sepolia.sol";
import {SeatTest} from "./support/SeatTest.sol";
import {Trees} from "./support/Trees.sol";

contract SeatLifecycleTest is SeatTest {
    function test_ConstructorReceiptAccountsForEveryZerothSeat() public {
        vm.recordLogs();
        DatMerkleHomecoming deployed = new DatMerkleHomecoming(Sepolia.INDIVIDUALS, Sepolia.ORGS, HOLDER);
        Vm.Log[] memory logs = vm.getRecordedLogs();
        address child = address(deployed.registry());
        bytes32 recipient = bytes32(uint256(uint160(0x293a101C65A367263141E0F354f1c6fCD190CEf3)));
        assertEq(logs.length, 61);
        for (uint256 i; i < 60; ++i) {
            assertEq(logs[i].emitter, child);
            assertEq(logs[i].topics.length, 4);
            assertEq(logs[i].topics[0], IERC721.Transfer.selector);
            assertEq(logs[i].topics[1], bytes32(0));
            assertEq(logs[i].topics[2], recipient);
            assertEq(logs[i].topics[3], bytes32(i + 1));
            assertEq(logs[i].data.length, 0);
        }
        assertEq(logs[60].emitter, address(deployed));
        assertEq(logs[60].topics.length, 3);
        assertEq(logs[60].topics[0], DatMerkleHomecoming.RegistryCreated.selector);
        assertEq(logs[60].topics[1], bytes32(uint256(uint160(child))));
        assertEq(logs[60].topics[2], recipient);
    }

    function test_ZeroLiveSupplyDoesNotResetIdsRightsOrHistory() public {
        uint256 id = claim(true, 0);
        vm.startPrank(HOLDER);
        registry.anchorPointer(60, "ein:zeroth");
        registry.anchorPointer(id, "ein:org");
        for (uint256 i = id; i > 0; --i) {
            registry.exitSeat(i);
        }
        vm.stopPrank();
        assertEq(registry.balanceOf(HOLDER), 0);
        checkSupply(0, 1, 61);

        vm.expectRevert(DatMerkleHomecoming.AlreadyClaimed.selector);
        claim(true, 0);
        assertEq(claim(false, 0), 62);
        assertEq(registry.pointerCount(62), 0);
        assertEq(registry.pointers(60, 0), "ein:zeroth");
        assertEq(registry.pointers(61, 0), "ein:org");
        assertEq(registry.balanceOf(HOLDER), 1);
        checkSupply(1, 1, 61);
    }

    function test_TransfersFromZeroCannotMintOrResurrectSeats() public {
        address other = Trees.account(true, 3);
        vm.startPrank(HOLDER);
        registry.approve(other, 60);
        registry.exitSeat(60);
        vm.stopPrank();
        vm.startPrank(other);
        for (uint256 id = 60; id <= 61; ++id) {
            bytes memory missing = abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, id);
            vm.expectRevert(missing);
            registry.transferFrom(address(0), other, id);
            vm.expectRevert(missing);
            registry.safeTransferFrom(address(0), other, id, hex"01");
            vm.expectRevert(missing);
            registry.approve(HOLDER, id);
        }
        vm.stopPrank();
        assertEq(registry.balanceOf(other), 0);
        checkSupply(0, 0, 1);
        assertEq(claim(true, 3), 61);
        assertEq(registry.getApproved(61), address(0));
    }

    function test_ApprovedForwarderCannotActAsTransactionOrigin() public {
        address forwarder = Trees.account(false, 1);
        bytes32[] memory proof = Trees.proof(Trees.fixture(true), 0);
        vm.prank(HOLDER);
        registry.setApprovalForAll(forwarder, true);
        vm.startPrank(forwarder, HOLDER);
        vm.expectRevert(DatMerkleHomecoming.InvalidProof.selector);
        home.claimOrg(proof);
        vm.expectRevert(DatRegistry.OnlySeatHolder.selector);
        registry.anchorPointer(1, "ein:forwarded");
        vm.expectRevert(DatRegistry.OnlySeatHolder.selector);
        registry.exitSeat(1);
        vm.stopPrank();
        assertEq(registry.pointerCount(1), 0);
        assertEq(registry.ownerOf(1), HOLDER);
        assertFalse(home.claimedOrg(forwarder));
        assertEq(claim(true, 0), 61);
        checkSupply(0, 1, 0);
    }

    function test_StaleMintReturnRollsBackOnlyThePendingEntitlement() public {
        uint256 burned = claim(false, 0);
        vm.prank(HOLDER);
        registry.exitSeat(burned);
        // Exercise Homecoming's post-mint ID check independently of mint reverting.
        bytes memory mint = abi.encodeCall(registry.mintSeat, (HOLDER, DatRegistry.Pool.Organisation));
        vm.mockCall(address(registry), mint, abi.encode(burned));
        vm.expectRevert(stdError.assertionError);
        claim(true, 0);
        vm.clearMockedCalls();
        assertTrue(home.claimedIndividual(HOLDER));
        assertFalse(home.claimedOrg(HOLDER));
        checkSupply(1, 0, 1);
        assertEq(claim(true, 0), 62);
        checkSupply(1, 1, 1);
    }

    /// forge-config: default.fuzz.runs = 1000
    function testFuzz_AnchorDigestAndHistoryAcrossStorageBoundary(bytes32 word) public {
        uint256 id = claim(false, 0);
        uint256 sibling = claim(true, 0);
        string memory other = registry.tokenURI(sibling);
        bytes[3] memory values = [bytes.concat(bytes31(word)), bytes.concat(word), bytes.concat(word, hex"ff")];
        vm.startPrank(HOLDER);
        for (uint256 i; i < values.length; ++i) {
            vm.expectEmit(address(registry));
            emit DatRegistry.PointerAnchored(id, HOLDER, string(values[i]));
            vm.expectEmit(address(registry));
            emit IERC4906.MetadataUpdate(id);
            registry.anchorPointer(id, string(values[i]));

            string memory uri = registry.tokenURI{gas: 500_000}(id);
            string memory json = vm.replace(uri, "data:application/json;utf8,", "");
            assertEq(vm.parseJsonBytes32(json, ".latestPointerKeccak256"), keccak256(values[i]));
            assertEq(vm.parseJsonUint(json, ".attributes[1].value"), i + 1);
        }
        registry.exitSeat(id);
        vm.stopPrank();
        assertEq(registry.pointerCount(id), 3);
        for (uint256 i; i < values.length; ++i) {
            assertEq(bytes(registry.pointers(id, i)), values[i]);
        }
        assertEq(registry.tokenURI(sibling), other);
        checkSupply(1, 1, 1);
    }
}
