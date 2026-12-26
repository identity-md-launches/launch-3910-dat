// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {SeatTest} from "./support/SeatTest.sol";
import {Trees} from "./support/Trees.sol";
import {Sepolia} from "../script/Sepolia.sol";
import {DatMerkleHomecoming} from "../src/DatMerkleHomecoming.sol";
import {DatRegistry} from "../src/DatRegistry.sol";
import {SeatTerms} from "../src/SeatTerms.sol";

/// @dev Report claim state at the moment the external mint is entered, then force rollback.
contract MintObserver {
    error Observed(
        address account, DatRegistry.Pool pool, bool individual, bool org, uint256 individuals, uint256 orgs
    );

    function mintSeat(address account, DatRegistry.Pool pool) external view returns (uint256) {
        DatMerkleHomecoming caller = DatMerkleHomecoming(msg.sender);
        revert Observed(
            account,
            pool,
            caller.claimedIndividual(account),
            caller.claimedOrg(account),
            caller.claimedIndividuals(),
            caller.claimedOrgs()
        );
    }
}

contract InteractionTest is SeatTest {
    function test_ExternalMintSeesClaimEffectsBeforeInteraction() public {
        // Instrument the call boundary in this test VM only.
        vm.etch(address(registry), type(MintObserver).runtimeCode);
        vm.expectRevert(
            abi.encodeWithSelector(
                MintObserver.Observed.selector, HOLDER, DatRegistry.Pool.Individual, true, false, 1, 0
            )
        );
        claim(false, 0);
        vm.expectRevert(
            abi.encodeWithSelector(
                MintObserver.Observed.selector, HOLDER, DatRegistry.Pool.Organisation, false, true, 0, 1
            )
        );
        claim(true, 0);
        assertEq(home.totalSeatsIssued(), 60);
        assertFalse(home.claimedOrg(HOLDER));
        assertFalse(home.claimedIndividual(HOLDER));
    }

    function test_NoNativeDepositsOrPayableClaims() public {
        vm.deal(HOLDER, 3 wei);
        vm.startPrank(HOLDER);
        (bool sent,) = address(registry).call{value: 1 wei}("");
        assertFalse(sent);
        (sent,) = address(home).call{value: 1 wei}("");
        assertFalse(sent);
        bytes32[] memory proof = Trees.proof(Trees.fixture(false), 0);
        (sent,) = address(home).call{value: 1 wei}(abi.encodeCall(home.claimIndividual, (proof)));
        assertFalse(sent);
        vm.stopPrank();
        assertEq(address(registry).balance, 0);
        assertEq(address(home).balance, 0);
        checkSupply(0, 0, 0);
    }
}

contract RejectingWallet {
    function claim(DatMerkleHomecoming home) external returns (uint256) {
        return home.claimIndividual(new bytes32[](0));
    }

    function exit(DatRegistry registry, uint256 id) external {
        registry.exitSeat(id);
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        revert("unexpected receiver hook");
    }
}

contract ContractWalletTest is Test {
    function test_ClaimantIsNeverCalledBack() public {
        RejectingWallet wallet = new RejectingWallet();
        DatMerkleHomecoming home = new DatMerkleHomecoming(Trees.leaf(address(wallet)), Sepolia.ORGS, Sepolia.HOLDER);
        DatRegistry registry = home.registry();
        uint256 id = wallet.claim(home);
        assertEq(registry.ownerOf(id), address(wallet));
        wallet.exit(registry, id);
        assertEq(registry.balanceOf(address(wallet)), 0);
        assertTrue(home.claimedIndividual(address(wallet)));
    }
}

contract RegistryConstructorTest is Test {
    function test_RejectZeroMinterAndWrongHolder() public {
        vm.expectRevert(DatRegistry.InvalidMinter.selector);
        new DatRegistry(address(0), Sepolia.HOLDER);
        vm.expectRevert(SeatTerms.WrongZerothHolder.selector);
        new DatRegistry(address(this), address(this));
    }
}
