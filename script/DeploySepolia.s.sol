// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {DatMerkleHomecoming} from "../src/DatMerkleHomecoming.sol";
import {DatRegistry} from "../src/DatRegistry.sol";
import {Sepolia} from "./Sepolia.sol";

/// @notice Local rehearsal of the Sepolia constructor arguments. No signer or broadcast.
contract DeploySepolia {
    error WrongChain();

    function run() external returns (DatMerkleHomecoming homecoming, DatRegistry registry) {
        if (block.chainid != Sepolia.CHAIN_ID) revert WrongChain();
        homecoming = new DatMerkleHomecoming(Sepolia.INDIVIDUALS, Sepolia.ORGS, Sepolia.HOLDER);
        registry = homecoming.registry();
        assert(registry.minter() == address(homecoming));
        assert(registry.balanceOf(Sepolia.HOLDER) == homecoming.MAX_ZEROTH());
        assert(registry.totalSupply() == homecoming.totalSeatsIssued());
    }
}
