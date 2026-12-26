// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {DeploySepolia} from "../script/DeploySepolia.s.sol";
import {Sepolia} from "../script/Sepolia.sol";
import {DatMerkleHomecoming} from "../src/DatMerkleHomecoming.sol";
import {DatRegistry} from "../src/DatRegistry.sol";
import {SeatTerms} from "../src/SeatTerms.sol";

contract SepoliaScriptTest is Test {
    function test_SepoliaRehearsalAndZerothAllocation() public {
        vm.chainId(11155111);
        DeploySepolia script = new DeploySepolia();
        vm.prank(Sepolia.HOLDER);
        (DatMerkleHomecoming home, DatRegistry registry) = script.run();

        assertEq(home.individualsMerkleRoot(), Sepolia.INDIVIDUALS);
        assertEq(home.orgsMerkleRoot(), Sepolia.ORGS);
        assertEq(home.zerothHolder(), Sepolia.HOLDER);
        assertEq(registry.zerothHolder(), Sepolia.HOLDER);
        assertEq(address(home.registry()), address(registry));
        assertEq(registry.minter(), address(home));
        assertEq(home.MAX_INDIVIDUALS(), 1470);
        assertEq(home.MAX_ZEROTH(), 60);
        assertEq(home.MAX_ORGS(), 1470);
        assertEq(home.MAX_SEATS(), 3000);
        assertEq(registry.MAX_SEATS(), 3000);
        assertEq(registry.balanceOf(Sepolia.HOLDER), 60);
        assertEq(registry.exitedSeats(), 0);
        assertEq(home.totalSeatsIssued(), 60);
        assertEq(home.claimedIndividuals(), 0);
        assertEq(home.claimedOrgs(), 0);
        assertFalse(home.claimedIndividual(Sepolia.HOLDER));
        assertFalse(home.claimedOrg(Sepolia.HOLDER));
        for (uint256 i = 1; i <= 60; ++i) {
            assertEq(registry.ownerOf(i), Sepolia.HOLDER);
            assertEq(uint256(registry.poolOf(i)), uint256(DatRegistry.Pool.Zeroth));
        }
    }

    function test_ScriptRejectsWrongNetwork() public {
        vm.chainId(1);
        DeploySepolia script = new DeploySepolia();
        vm.expectRevert(DeploySepolia.WrongChain.selector);
        script.run();
    }
}

contract DeploymentTest is Test {
    function test_Create2BindsChildWithoutFactoryPrivileges() public {
        bytes32 salt = keccak256("homecoming deployment rehearsal");
        bytes memory args = abi.encode(Sepolia.INDIVIDUALS, Sepolia.ORGS, Sepolia.HOLDER);
        bytes memory init = bytes.concat(type(DatMerkleHomecoming).creationCode, args);
        assertLe(init.length, 49_152);
        address expectedHome = vm.computeCreate2Address(salt, keccak256(init), address(this));
        address expectedRegistry = vm.computeCreateAddress(expectedHome, 1);
        vm.expectEmit(expectedHome);
        emit DatMerkleHomecoming.RegistryCreated(expectedRegistry, Sepolia.HOLDER);
        DatMerkleHomecoming home =
            new DatMerkleHomecoming{salt: salt}(Sepolia.INDIVIDUALS, Sepolia.ORGS, Sepolia.HOLDER);
        DatRegistry registry = home.registry();
        assertEq(address(home), expectedHome);
        assertEq(address(registry), expectedRegistry);
        assertEq(registry.minter(), expectedHome);
        assertGt(expectedHome.code.length, 0);
        assertGt(expectedRegistry.code.length, 0);
        assertLe(expectedHome.code.length, 24_576);
        assertLe(expectedRegistry.code.length, 24_576);
        vm.expectRevert(DatRegistry.OnlyMinter.selector);
        registry.mintSeat(address(this), DatRegistry.Pool.Individual);
    }

    function test_InvalidRootOrHolderPreventsDeployment() public {
        vm.expectRevert(DatMerkleHomecoming.InvalidRoot.selector);
        new DatMerkleHomecoming(bytes32(0), Sepolia.ORGS, Sepolia.HOLDER);
        vm.expectRevert(DatMerkleHomecoming.InvalidRoot.selector);
        new DatMerkleHomecoming(Sepolia.INDIVIDUALS, bytes32(0), Sepolia.HOLDER);
        vm.expectRevert(SeatTerms.WrongZerothHolder.selector);
        new DatMerkleHomecoming(Sepolia.INDIVIDUALS, Sepolia.ORGS, address(this));
        vm.expectRevert(SeatTerms.WrongZerothHolder.selector);
        new DatMerkleHomecoming(Sepolia.INDIVIDUALS, Sepolia.ORGS, address(0));
    }
}
