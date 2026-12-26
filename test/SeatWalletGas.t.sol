// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {DatRegistry} from "../src/DatRegistry.sol";
import {SeatTest} from "./support/SeatTest.sol";
import {Trees} from "./support/Trees.sol";
import {WalletGas} from "./support/WalletGas.sol";

contract SeatWalletGasTest is SeatTest, WalletGas, IERC721Receiver {
    function test_WalletGasForBothClaimsIncludingSecondPool() public {
        bytes32[] memory org = Trees.proof(Trees.fixture(true), 0);
        bytes32[] memory individual = Trees.proof(Trees.fixture(false), 0);
        assertSameAtWalletGas(HOLDER, address(home), abi.encodeCall(home.claimOrg, (org)));
        assertEq(claim(true, 0), 61);
        assertSameAtWalletGas(HOLDER, address(home), abi.encodeCall(home.claimIndividual, (individual)));
        assertTrue(home.claimedOrg(HOLDER));
        assertFalse(home.claimedIndividual(HOLDER));
        checkSupply(0, 1, 0);
    }

    function test_WalletGasForMaxAnchorApprovalsAndExit() public {
        uint256 id = claim(false, 1);
        address owner = Trees.account(false, 1);
        address target = address(registry);
        bytes32 word = keccak256("ein:nonzero storage");
        string memory pointer = string(abi.encode(word, word, word, word, word, word, word, word));
        assertEq(bytes(pointer).length, 256);
        assertSameAtWalletGas(owner, target, abi.encodeCall(registry.anchorPointer, (id, pointer)));
        assertSameAtWalletGas(owner, target, abi.encodeCall(registry.approve, (HOLDER, id)));
        assertSameAtWalletGas(owner, target, abi.encodeCall(registry.setApprovalForAll, (HOLDER, true)));

        // Burning the last seat clears both the holder's balance and a token approval.
        vm.startPrank(owner);
        registry.anchorPointer(id, pointer);
        registry.approve(HOLDER, id);
        vm.stopPrank();
        assertSameAtWalletGas(owner, target, abi.encodeCall(registry.exitSeat, (id)));
        assertEq(registry.ownerOf(id), owner);
        assertEq(registry.getApproved(id), HOLDER);
        assertEq(registry.pointers(id, 0), pointer);
        checkSupply(1, 0, 0);
    }

    // ERC721Utils catches a failed receiver call, but neither overload can reach it.
    function test_SafeTransfersRevertBeforeReceiverEvenForApprovedOperator() public {
        uint256 id = claim(true, 2);
        address owner = Trees.account(true, 2);
        vm.prank(owner);
        registry.setApprovalForAll(HOLDER, true);

        vm.expectCall(address(this), abi.encodePacked(IERC721Receiver.onERC721Received.selector), 0);
        vm.startPrank(HOLDER);
        vm.expectRevert(DatRegistry.Soulbound.selector);
        registry.safeTransferFrom(owner, address(this), id);
        vm.expectRevert(DatRegistry.Soulbound.selector);
        registry.safeTransferFrom(owner, address(this), id, hex"ff00");
        vm.stopPrank();
        assertEq(registry.ownerOf(id), owner);
        assertEq(registry.balanceOf(address(this)), 0);
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }
}
