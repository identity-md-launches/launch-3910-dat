// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {SeatTest} from "./support/SeatTest.sol";

contract MetadataTest is SeatTest {
    string private constant JSON_PREFIX = "data:application/json;utf8,";
    string private constant IMAGE_PREFIX = "data:image/svg+xml;base64,";

    function setUp() public override {
        super.setUp();
        // A history too large to include in a compact URI, with a full-size final entry.
        vm.startPrank(HOLDER);
        for (uint256 i; i < 64; ++i) {
            registry.anchorPointer(1, string(new bytes(256)));
        }
        vm.stopPrank();
    }

    function test_GasWithLongHistoryAndMaximumPointer() public {
        uint256 before = gasleft();
        string memory uri = registry.tokenURI(1);
        uint256 cost = before - gasleft();
        emit log_named_uint("tokenURI gas including external call and return data", cost);
        assertLt(cost, 500_000);
        assertLt(bytes(uri).length, 2048);
        string memory json = _json(uri);
        assertEq(vm.parseJsonUint(json, ".attributes[1].value"), 64);
        assertEq(vm.parseJsonBytes32(json, ".latestPointerKeccak256"), keccak256(new bytes(256)));
    }

    function test_AllPoolsRenderParseableJsonAndSingleBase64Svg() public {
        _checkBadge(2, "Zeroth");
        _checkBadge(claim(false, 0), "Individual");
        _checkBadge(claim(true, 0), "Organisation");
    }

    function test_PointerCannotInjectMetadataAndEveryAppendChangesUri() public {
        string memory initial = registry.tokenURI(2);
        bytes memory unsafeBytes = bytes.concat(bytes('"},"image":"bad#%00<svg onload="'), hex"ff000a5c");
        vm.startPrank(HOLDER);
        registry.anchorPointer(2, string(unsafeBytes));
        string memory anchored = registry.tokenURI(2);
        assertNotEq(anchored, initial);
        string memory json = _json(anchored);
        assertEq(vm.parseJsonBytes32(json, ".latestPointerKeccak256"), keccak256(unsafeBytes));
        assertEq(vm.parseJsonUint(json, ".attributes[1].value"), 1);
        assertEq(vm.parseJsonString(json, ".image"), vm.parseJsonString(_json(initial), ".image"));

        registry.anchorPointer(2, string(unsafeBytes));
        assertNotEq(registry.tokenURI(2), anchored);
        registry.anchorPointer(2, "");
        vm.stopPrank();
        json = _json(registry.tokenURI(2));
        assertEq(vm.parseJsonUint(json, ".attributes[1].value"), 3);
        assertEq(vm.parseJsonBytes32(json, ".latestPointerKeccak256"), keccak256(""));
    }

    function _json(string memory uri) private pure returns (string memory) {
        assertEq(vm.indexOf(uri, JSON_PREFIX), 0);
        return vm.replace(uri, JSON_PREFIX, "");
    }

    function _checkBadge(uint256 seatId, string memory label) private view {
        string memory uri = registry.tokenURI(seatId);
        assertEq(registry.tokenURI(seatId), uri);
        string memory json = _json(uri);
        assertEq(vm.parseJsonString(json, ".name"), string.concat("Sovereign Seat ", vm.toString(seatId)));
        assertEq(vm.parseJsonString(json, ".attributes[0].value"), label);
        assertEq(vm.parseJsonUint(json, ".attributes[1].value"), 0);
        assertEq(vm.parseJsonString(json, ".latestPointerKeccak256"), "");

        string memory image = vm.parseJsonString(json, ".image");
        assertEq(vm.indexOf(image, IMAGE_PREFIX), 0);
        string memory encoded = vm.replace(image, IMAGE_PREFIX, "");
        string memory svg = _decode(bytes(encoded));
        assertEq(vm.toBase64(svg), encoded);
        assertEq(vm.indexOf(svg, '<svg xmlns="http://www.w3.org/2000/svg"'), 0);
        assertEq(vm.indexOf(svg, "</svg>"), bytes(svg).length - 6);
        assertLt(vm.indexOf(svg, string.concat(">#", vm.toString(seatId), "</text>")), bytes(svg).length);
        assertLt(vm.indexOf(svg, string.concat(">", label, "</text>")), bytes(svg).length);
    }

    // Test-only decoder. A round trip through Foundry's independent encoder checks padding and alphabet.
    function _decode(bytes memory encoded) private pure returns (string memory) {
        bytes memory alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        uint256[256] memory lookup;
        for (uint256 i; i < alphabet.length; ++i) {
            lookup[uint8(alphabet[i])] = i;
        }
        uint256 end = encoded.length;
        while (end > 0 && encoded[end - 1] == "=") --end;
        bytes memory raw = new bytes(end * 6 / 8);
        uint256 buffer;
        uint256 bits;
        uint256 next;
        for (uint256 i; i < end; ++i) {
            buffer = (buffer << 6) | lookup[uint8(encoded[i])];
            bits += 6;
            if (bits >= 8) {
                bits -= 8;
                raw[next++] = bytes1(uint8((buffer >> bits) & 0xff));
            }
        }
        return string(raw);
    }
}
