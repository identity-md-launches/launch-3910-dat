// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {TestBase} from "forge-std/Base.sol";
import {StdAssertions} from "forge-std/StdAssertions.sol";
import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {DatMerkleHomecoming} from "../src/DatMerkleHomecoming.sol";
import {DatRegistry} from "../src/DatRegistry.sol";
import {Sepolia} from "../script/Sepolia.sol";
import {SeatTest} from "./support/SeatTest.sol";
import {Trees} from "./support/Trees.sol";

/// @dev The two four-leaf fixtures have seven distinct wallets. Model the entitlements
/// separately from the live balances, including the wallet that starts with 60 seats.
contract SeatHandler is TestBase, StdAssertions {
    struct Account {
        uint256 balance;
        bool individual;
        bool org;
    }

    struct Seat {
        address holder;
        DatRegistry.Pool pool;
        bool exited;
        bool touched;
        bytes32[] anchors;
    }

    DatMerkleHomecoming private immutable home;
    DatRegistry private immutable registry;
    address[7] private actors;
    mapping(address => Account) private accounts;
    mapping(uint256 => Seat) private seats;
    uint256 public individuals;
    uint256 public orgs;
    uint256 public exits;
    bytes4 private unexpectedCall;

    constructor(DatMerkleHomecoming home_) {
        home = home_;
        registry = home_.registry();
        actors[0] = Sepolia.HOLDER;
        for (uint256 i = 1; i <= 3; ++i) {
            actors[i] = Trees.account(false, i);
            actors[i + 3] = Trees.account(true, i);
        }
        accounts[Sepolia.HOLDER].balance = 60;
        for (uint256 id = 1; id <= 60; ++id) {
            seats[id].holder = Sepolia.HOLDER;
        }
    }

    function claim(bool org, uint256 seed) external {
        uint256 index = seed % 4;
        address actor = Trees.account(org, index);
        Account storage account = accounts[actor];
        bytes32[] memory proof = Trees.proof(Trees.fixture(org), index);
        bytes memory data = org ? abi.encodeCall(home.claimOrg, (proof)) : abi.encodeCall(home.claimIndividual, (proof));
        if (org ? account.org : account.individual) {
            _call(
                actor, address(home), data, false, abi.encodeWithSelector(DatMerkleHomecoming.AlreadyClaimed.selector)
            );
            return;
        }

        uint256 id = 61 + individuals + orgs;
        if (!_call(actor, address(home), data, true, abi.encode(id))) return;
        seats[id].holder = actor;
        ++account.balance;
        if (org) {
            account.org = true;
            ++orgs;
            seats[id].pool = DatRegistry.Pool.Organisation;
        } else {
            account.individual = true;
            ++individuals;
            seats[id].pool = DatRegistry.Pool.Individual;
        }
    }

    function anchor(uint256 seed, bytes calldata value) external {
        uint256 id = _pickSeat(seed);
        Seat storage seat = seats[id];
        bytes memory data = abi.encodeCall(registry.anchorPointer, (id, string(value)));
        if (seat.exited) {
            _call(seat.holder, address(registry), data, false, _missing(id));
        } else if (value.length > 256) {
            _call(
                seat.holder, address(registry), data, false, abi.encodeWithSelector(DatRegistry.PointerTooLong.selector)
            );
        } else if (_call(seat.holder, address(registry), data, true, "")) {
            seat.anchors.push(keccak256(value));
        }
    }

    function exit(uint256 seed) external {
        uint256 id = _pickSeat(seed);
        Seat storage seat = seats[id];
        bytes memory data = abi.encodeCall(registry.exitSeat, (id));
        if (seat.exited) {
            _call(seat.holder, address(registry), data, false, _missing(id));
        } else if (_call(seat.holder, address(registry), data, true, "")) {
            seat.exited = true;
            --accounts[seat.holder].balance;
            ++exits;
        }
    }

    function tryDelegate(uint256 seed, bool all, uint8 action) external {
        uint256 id = _pickSeat(seed);
        address holder = seats[id].holder;
        address delegate = holder == actors[0] ? actors[1] : actors[0];
        bytes memory approval = abi.encodeCall(registry.approve, (delegate, id));
        if (seats[id].exited) {
            _call(holder, address(registry), approval, false, _missing(id));
            return;
        }
        if (all) approval = abi.encodeCall(registry.setApprovalForAll, (delegate, true));
        if (!_call(holder, address(registry), approval, true, "")) return;

        bytes memory data;
        bytes4 reason = DatRegistry.OnlySeatHolder.selector;
        if (action % 3 == 0) {
            data = abi.encodeCall(registry.transferFrom, (holder, delegate, id));
            reason = DatRegistry.Soulbound.selector;
        } else if (action % 3 == 1) {
            data = abi.encodeCall(registry.exitSeat, (id));
        } else {
            data = abi.encodeCall(registry.anchorPointer, (id, "ein:delegate"));
        }
        _call(delegate, address(registry), data, false, abi.encodeWithSelector(reason));
    }

    // Give newly issued seats as much exercise as the entire initial allocation.
    function _pickSeat(uint256 seed) private returns (uint256 id) {
        uint256 claims = individuals + orgs;
        if (claims == 0 || seed % 2 == 0) id = 1 + (seed / 2) % 60;
        else id = 61 + (seed / 2) % claims;
        seats[id].touched = true;
    }

    function _missing(uint256 id) private pure returns (bytes memory) {
        return abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, id);
    }

    // A reverting handler can be discarded by Foundry. Preserve unexpected success,
    // failure or return data for the invariant to report, including failed valid calls.
    function _call(address actor, address target, bytes memory data, bool success, bytes memory expected)
        private
        returns (bool)
    {
        vm.prank(actor);
        (bool ok, bytes memory result) = target.call(data);
        if (ok != success || keccak256(result) != keccak256(expected)) {
            unexpectedCall = bytes4(data);
            return false;
        }
        return true;
    }

    function checkLedger(bool checkAll) external view {
        assertEq(unexpectedCall, bytes4(0), "unexpected call outcome");
        uint256 balances;
        for (uint256 i; i < actors.length; ++i) {
            address actor = actors[i];
            Account storage account = accounts[actor];
            assertEq(home.claimedIndividual(actor), account.individual);
            assertEq(home.claimedOrg(actor), account.org);
            uint256 balance = registry.balanceOf(actor);
            assertEq(balance, account.balance);
            balances += balance;
        }
        assertEq(balances, registry.totalSupply());
        for (uint256 id = 1; id <= 60 + individuals + orgs; ++id) {
            Seat storage seat = seats[id];
            if (!checkAll && id <= 60 && !seat.touched) continue;
            if (seat.exited) {
                (bool ok, bytes memory error) = address(registry).staticcall(abi.encodeCall(registry.ownerOf, (id)));
                assertFalse(ok, "burned seat has an owner");
                assertEq(error, _missing(id));
            } else {
                assertEq(registry.ownerOf(id), seat.holder);
                assertEq(uint256(registry.poolOf(id)), uint256(seat.pool));
            }
            assertEq(registry.pointerCount(id), seat.anchors.length);
            for (uint256 j; j < seat.anchors.length; ++j) {
                assertEq(keccak256(bytes(registry.pointers(id, j))), seat.anchors[j]);
            }
        }
    }
}

contract SeatInvariantTest is SeatTest {
    SeatHandler private handler;

    function setUp() public override {
        super.setUp();
        handler = new SeatHandler(home);
        targetContract(address(handler));
    }

    /// forge-config: default.invariant.runs = 256
    /// forge-config: default.invariant.depth = 48
    function invariant_OnlyValidClaimsAndExitsChangeSeatAccounting() public view {
        checkSupply(handler.individuals(), handler.orgs(), handler.exits());
        handler.checkLedger(false);
    }

    // Every unused right must still work after a random sequence. Every spent one
    // must reject replay, even if its seat exited. Check all 60 initial IDs too.
    function afterInvariant() public {
        for (uint256 i; i < 4; ++i) {
            handler.claim(false, i);
            handler.claim(true, i);
        }
        handler.checkLedger(true);
        checkSupply(4, 4, handler.exits());
    }
}
