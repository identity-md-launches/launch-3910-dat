// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Sepolia} from "../../script/Sepolia.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";

/// @dev Independent of the verifier. Complete tree in a one-indexed binary heap.
library Trees {
    function leaf(address wallet) internal pure returns (bytes32) {
        return keccak256(bytes.concat(bytes20(wallet)));
    }

    function pair(bytes32 a, bytes32 b) internal pure returns (bytes32) {
        return a <= b ? keccak256(abi.encode(a, b)) : keccak256(abi.encode(b, a));
    }

    function build(address[] memory accounts) internal pure returns (bytes32[] memory nodes) {
        uint256 n = accounts.length;
        require(n != 0 && (n & (n - 1)) == 0);
        nodes = new bytes32[](2 * n);
        for (uint256 i; i < n; ++i) {
            nodes[n + i] = leaf(accounts[i]);
        }
        while (n > 1) {
            --n;
            nodes[n] = pair(nodes[2 * n], nodes[2 * n + 1]);
        }
    }

    function proof(bytes32[] memory nodes, uint256 index) internal pure returns (bytes32[] memory siblings) {
        uint256 n = nodes.length / 2;
        require(index < n);
        uint256 depth;
        for (uint256 i = n; i > 1; i /= 2) {
            ++depth;
        }
        siblings = new bytes32[](depth);
        uint256 cursor = n + index;
        for (uint256 level; level < depth; ++level) {
            siblings[level] = nodes[cursor ^ 1];
            cursor /= 2;
        }
    }

    function account(bool org, uint256 i) internal pure returns (address) {
        if (i == 0) return Sepolia.HOLDER;
        string memory label =
            string.concat("dat-homecoming/sepolia/", org ? "orgs/" : "individuals/", Strings.toString(i));
        // The generator uses the low 20 bytes of each test label hash.
        return address(uint160(uint256(keccak256(bytes(label)))));
    }

    function fixture(bool org) internal pure returns (bytes32[] memory) {
        address[] memory accounts = new address[](4);
        for (uint256 i; i < accounts.length; ++i) {
            accounts[i] = account(org, i);
        }
        return build(accounts);
    }
}
