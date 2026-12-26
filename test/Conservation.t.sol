// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {SeatTest} from "./support/SeatTest.sol";
import {Trees} from "./support/Trees.sol";
import {DatMerkleHomecoming} from "../src/DatMerkleHomecoming.sol";

contract ConservationTest is SeatTest {
    struct Model {
        uint256 individuals;
        uint256 orgs;
        uint256 exits;
        uint256 zerothExits;
        uint256[8] issuedIds;
        bool[8] exited;
        uint256[8] anchorCounts;
    }

    /// @dev Each byte selects one of the eight entitlements and a transition.
    /// The holder has two entitlements in addition to its original Zeroth seats.
    function testFuzz_ConservationAfterEveryAction(bytes32 actions) public {
        Model memory model;
        for (uint256 i; i < actions.length; ++i) {
            uint256 action = uint8(actions[i]);
            if (action % 8 == 7) {
                vm.prank(HOLDER);
                registry.exitSeat(++model.zerothExits);
                ++model.exits;
            } else {
                _step(model, (action / 8) % 8, action % 3);
            }
            checkSupply(model.individuals, model.orgs, model.exits);
        }

        for (uint256 slot; slot < 8; ++slot) {
            bool org = slot >= 4;
            address wallet = Trees.account(org, slot % 4);
            uint256 id = model.issuedIds[slot];
            assertEq(org ? home.claimedOrg(wallet) : home.claimedIndividual(wallet), id != 0);
            if (id == 0) continue;
            assertEq(registry.pointerCount(id), model.anchorCounts[slot]);
            if (!model.exited[slot]) assertEq(registry.ownerOf(id), wallet);
        }
        uint256 expectedBalance = 60 - model.zerothExits;
        if (model.issuedIds[0] != 0 && !model.exited[0]) ++expectedBalance;
        if (model.issuedIds[4] != 0 && !model.exited[4]) ++expectedBalance;
        assertEq(registry.balanceOf(HOLDER), expectedBalance);
    }

    function _step(Model memory model, uint256 slot, uint256 operation) private {
        bool org = slot >= 4;
        uint256 index = slot % 4;
        uint256 id = model.issuedIds[slot];
        if (id == 0) {
            id = claim(org, index);
            if (org) ++model.orgs;
            else ++model.individuals;
            assertEq(id, model.individuals + 60 + model.orgs);
            model.issuedIds[slot] = id;
        } else if (model.exited[slot] || operation == 0) {
            vm.expectRevert(DatMerkleHomecoming.AlreadyClaimed.selector);
            claim(org, index);
        } else if (operation == 1) {
            vm.prank(Trees.account(org, index));
            registry.anchorPointer(id, "ein:homecoming");
            ++model.anchorCounts[slot];
        } else {
            vm.prank(Trees.account(org, index));
            registry.exitSeat(id);
            model.exited[slot] = true;
            ++model.exits;
        }
    }
}
