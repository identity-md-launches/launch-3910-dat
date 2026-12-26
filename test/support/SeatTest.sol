// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {Sepolia} from "../../script/Sepolia.sol";
import {DatMerkleHomecoming} from "../../src/DatMerkleHomecoming.sol";
import {DatRegistry} from "../../src/DatRegistry.sol";
import {Trees} from "./Trees.sol";

abstract contract SeatTest is Test {
    DatMerkleHomecoming internal home;
    DatRegistry internal registry;
    address internal constant HOLDER = Sepolia.HOLDER;

    function setUp() public virtual {
        home = new DatMerkleHomecoming(Sepolia.INDIVIDUALS, Sepolia.ORGS, HOLDER);
        registry = home.registry();
    }

    function claim(bool org, uint256 i) internal returns (uint256) {
        bytes32[] memory proof = Trees.proof(Trees.fixture(org), i);
        vm.prank(Trees.account(org, i));
        return org ? home.claimOrg(proof) : home.claimIndividual(proof);
    }

    function checkSupply(uint256 individuals, uint256 orgs, uint256 exits) internal view {
        assertLe(individuals, 1470);
        assertLe(orgs, 1470);
        uint256 issued = individuals + 60 + orgs;
        assertLe(issued, 3000);
        assertEq(home.claimedIndividuals(), individuals);
        assertEq(home.claimedOrgs(), orgs);
        assertEq(home.zerothAllocated(), 60);
        assertEq(home.totalSeatsIssued(), issued);
        assertEq(registry.totalSeatsIssued(), issued);
        assertEq(registry.exitedSeats(), exits);
        assertEq(registry.totalSupply(), issued - exits);
    }
}
