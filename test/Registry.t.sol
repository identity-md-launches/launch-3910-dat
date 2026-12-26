// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IERC4906} from "@openzeppelin/contracts/interfaces/IERC4906.sol";
import {SeatTest} from "./support/SeatTest.sol";
import {Trees} from "./support/Trees.sol";
import {DatRegistry} from "../src/DatRegistry.sol";

contract RegistryTest is SeatTest {
    function test_NameSymbolAndInterfaceIds() public view {
        assertEq(registry.name(), "Sovereign Seat");
        assertEq(registry.symbol(), "DATSEAT");
        assertTrue(registry.supportsInterface(0x01ffc9a7)); // ERC-165
        assertTrue(registry.supportsInterface(0x80ac58cd)); // ERC-721
        assertTrue(registry.supportsInterface(0x5b5e139f)); // ERC-721 Metadata
        assertTrue(registry.supportsInterface(0x49064906)); // ERC-4906
        assertFalse(registry.supportsInterface(0xffffffff));
        assertFalse(registry.supportsInterface(0x00000000));
    }

    function test_OnlyMinterAndNoAdditionalZerothSeats() public {
        vm.prank(HOLDER);
        vm.expectRevert(DatRegistry.OnlyMinter.selector);
        registry.mintSeat(HOLDER, DatRegistry.Pool.Individual);

        vm.startPrank(address(home));
        vm.expectRevert(DatRegistry.ZerothClosed.selector);
        registry.mintSeat(HOLDER, DatRegistry.Pool.Zeroth);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidReceiver.selector, address(0)));
        registry.mintSeat(address(0), DatRegistry.Pool.Organisation);
        vm.stopPrank();
        checkSupply(0, 0, 0);
    }

    function test_TransferToZeroIsNotAnExit() public {
        vm.startPrank(HOLDER);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidReceiver.selector, address(0)));
        registry.transferFrom(HOLDER, address(0), 1);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721InvalidReceiver.selector, address(0)));
        registry.safeTransferFrom(HOLDER, address(0), 1);
        vm.stopPrank();
        assertEq(registry.ownerOf(1), HOLDER);
        checkSupply(0, 0, 0);
    }

    function test_ApprovalsNeverDelegateTransferExitOrPointerRights() public {
        address approved = Trees.account(false, 2);
        address operator = Trees.account(true, 3);
        vm.startPrank(HOLDER);
        registry.approve(approved, 10);
        registry.setApprovalForAll(operator, true);
        vm.stopPrank();
        assertEq(registry.getApproved(10), approved);
        assertTrue(registry.isApprovedForAll(HOLDER, operator));
        _checkOutsider(approved);
        _checkOutsider(operator);
        _checkOutsider(address(this));
        assertEq(registry.pointerCount(10), 0);
        assertEq(registry.ownerOf(10), HOLDER);
        vm.prank(HOLDER);
        registry.exitSeat(10);
        checkSupply(0, 0, 1);
    }

    function _checkOutsider(address caller) private {
        vm.startPrank(caller);
        vm.expectRevert(DatRegistry.Soulbound.selector);
        registry.transferFrom(HOLDER, caller, 10);
        vm.expectRevert(DatRegistry.OnlySeatHolder.selector);
        registry.exitSeat(10);
        vm.expectRevert(DatRegistry.OnlySeatHolder.selector);
        registry.anchorPointer(10, "did:plc:other");
        vm.stopPrank();
    }

    function testFuzz_AllTransferOverloadsAreSoulbound(address to) public {
        vm.assume(to != address(0));
        uint256 id = claim(true, 1);
        address owner = Trees.account(true, 1);
        vm.startPrank(owner);
        vm.expectRevert(DatRegistry.Soulbound.selector);
        registry.transferFrom(owner, to, id);
        vm.expectRevert(DatRegistry.Soulbound.selector);
        registry.safeTransferFrom(owner, to, id);
        vm.expectRevert(DatRegistry.Soulbound.selector);
        registry.safeTransferFrom(owner, to, id, hex"1234");
        vm.expectRevert(DatRegistry.Soulbound.selector);
        registry.transferFrom(owner, owner, id);
        vm.stopPrank();
        assertEq(registry.ownerOf(id), owner);
        assertEq(registry.balanceOf(owner), 1);
        checkSupply(0, 1, 0);
    }

    function test_AnchorsEmitBothEventsAndHistorySurvivesExit() public {
        uint256 id = claim(false, 1);
        address owner = Trees.account(false, 1);
        string memory first = "did:plc:original";
        string memory second = unicode"ein:place/東京";
        vm.startPrank(owner);
        vm.expectEmit(address(registry));
        emit DatRegistry.PointerAnchored(id, owner, first);
        vm.expectEmit(address(registry));
        emit IERC4906.MetadataUpdate(id);
        registry.anchorPointer(id, first);
        vm.expectEmit(address(registry));
        emit DatRegistry.PointerAnchored(id, owner, second);
        vm.expectEmit(address(registry));
        emit IERC4906.MetadataUpdate(id);
        registry.anchorPointer(id, second);
        registry.anchorPointer(id, second);
        assertEq(registry.pointerCount(id), 3);
        assertEq(registry.pointerCount(1), 0);
        vm.expectEmit(address(registry));
        emit IERC721.Transfer(owner, address(0), id);
        registry.exitSeat(id);
        vm.stopPrank();
        assertEq(registry.balanceOf(owner), 0);
        assertEq(registry.pointerCount(id), 3);
        assertEq(registry.pointers(id, 0), first);
        assertEq(registry.pointers(id, 1), second);
        assertEq(registry.pointers(id, 2), second);
        _checkNonexistent(id, owner);
        checkSupply(1, 0, 1);
    }

    function test_UnissuedIdsCannotBeUsed() public {
        _checkNonexistent(0, HOLDER);
        _checkNonexistent(61, HOLDER);
        _checkNonexistent(type(uint256).max, HOLDER);
        checkSupply(0, 0, 0);
    }

    function _checkNonexistent(uint256 id, address caller) private {
        bytes memory reason = abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, id);
        vm.startPrank(caller);
        vm.expectRevert(reason);
        registry.ownerOf(id);
        vm.expectRevert(reason);
        registry.getApproved(id);
        vm.expectRevert(reason);
        registry.tokenURI(id);
        vm.expectRevert(reason);
        registry.poolOf(id);
        vm.expectRevert(reason);
        registry.exitSeat(id);
        vm.expectRevert(reason);
        registry.anchorPointer(id, "ein:new");
        vm.stopPrank();
    }

    function test_ByteLimitIncludesMultibyteCharacters() public {
        string memory atLimit = string.concat(string(new bytes(253)), unicode"森");
        assertEq(bytes(atLimit).length, 256);
        assertEq(registry.MAX_POINTER_BYTES(), 256);
        vm.startPrank(HOLDER);
        registry.anchorPointer(1, atLimit);
        vm.expectRevert(DatRegistry.PointerTooLong.selector);
        registry.anchorPointer(1, string.concat(atLimit, "!"));
        vm.stopPrank();
        assertEq(registry.pointerCount(1), 1);
        assertEq(registry.pointers(1, 0), atLimit);
    }

    function testFuzz_AppendOnlyBytes(bytes calldata value) public {
        vm.startPrank(HOLDER);
        registry.anchorPointer(1, "ein:first");
        if (value.length <= 256) {
            registry.anchorPointer(1, string(value));
            assertEq(registry.pointerCount(1), 2);
            assertEq(bytes(registry.pointers(1, 1)), value);
        } else {
            vm.expectRevert(DatRegistry.PointerTooLong.selector);
            registry.anchorPointer(1, string(value));
            assertEq(registry.pointerCount(1), 1);
        }
        vm.stopPrank();
        assertEq(registry.pointers(1, 0), "ein:first");
        checkSupply(0, 0, 0);
    }
}
