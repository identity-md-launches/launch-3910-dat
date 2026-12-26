// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {IERC4906} from "@openzeppelin/contracts/interfaces/IERC4906.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {SeatTerms} from "./SeatTerms.sol";

/// @notice Soulbound seats with permanent public anchor histories.
contract DatRegistry is ERC721, IERC4906, SeatTerms {
    enum Pool {
        Zeroth,
        Individual,
        Organisation
    }

    uint256 public constant MAX_POINTER_BYTES = 256;
    address public immutable minter;
    uint256 public totalSeatsIssued;
    uint256 public exitedSeats;

    mapping(uint256 => Pool) private _pools;
    mapping(uint256 => string[]) public pointers;

    error InvalidMinter();
    error OnlyMinter();
    error ZerothClosed();
    error SeatLimitReached();
    error Soulbound();
    error OnlySeatHolder();
    error PointerTooLong();

    event PointerAnchored(uint256 indexed seatId, address indexed holder, string pointer);

    constructor(address minter_, address holder) ERC721("Sovereign Seat", "DATSEAT") SeatTerms(holder) {
        if (minter_ == address(0)) revert InvalidMinter();
        minter = minter_;
        // Pool.Zeroth is the default. No receiver callbacks during construction.
        for (uint256 seatId = 1; seatId <= MAX_ZEROTH; ++seatId) {
            _mint(holder, seatId);
        }
        totalSeatsIssued = MAX_ZEROTH;
    }

    function supportsInterface(bytes4 interfaceId) public view override(ERC721, IERC165) returns (bool) {
        return interfaceId == 0x49064906 || super.supportsInterface(interfaceId);
    }

    function totalSupply() external view returns (uint256) {
        return totalSeatsIssued - exitedSeats;
    }

    function poolOf(uint256 seatId) external view returns (Pool) {
        _requireOwned(seatId);
        return _pools[seatId];
    }

    /// @dev Homecoming always mints to the caller who requested the seat. Using _mint also
    /// supports contract accounts without receiver hooks and avoids calling untrusted code.
    function mintSeat(address account, Pool pool) external returns (uint256 seatId) {
        if (msg.sender != minter) revert OnlyMinter();
        if (pool == Pool.Zeroth) revert ZerothClosed();
        if (totalSeatsIssued >= MAX_SEATS) revert SeatLimitReached();

        seatId = ++totalSeatsIssued;
        _pools[seatId] = pool;
        _mint(account, seatId);
    }

    /// @notice Irreversibly exit. Approvals never confer this right.
    function exitSeat(uint256 seatId) external {
        if (msg.sender != ownerOf(seatId)) revert OnlySeatHolder();
        ++exitedSeats;
        _burn(seatId);
    }

    /// @notice Append opaque public bytes, typically a DID or ein: pointer. Entries survive exit.
    function anchorPointer(uint256 seatId, string calldata pointer) external {
        if (msg.sender != ownerOf(seatId)) revert OnlySeatHolder();
        if (bytes(pointer).length > MAX_POINTER_BYTES) revert PointerTooLong();

        pointers[seatId].push(pointer);
        emit PointerAnchored(seatId, msg.sender, pointer);
        emit MetadataUpdate(seatId);
    }

    function pointerCount(uint256 seatId) external view returns (uint256) {
        return pointers[seatId].length;
    }

    /// @dev Only mint and burn may pass. All three public transfer paths go through here.
    function _update(address to, uint256 seatId, address auth) internal override returns (address) {
        if (_ownerOf(seatId) != address(0) && to != address(0)) revert Soulbound();
        return super._update(to, seatId, auth);
    }

    /// @notice UTF-8 JSON with a single Base64 layer for the SVG.
    /// @dev Render a digest instead of interpolating untrusted bytes into JSON or XML.
    /// Cost is independent of history depth: only the last entry is read.
    function tokenURI(uint256 seatId) public view override(ERC721) returns (string memory) {
        _requireOwned(seatId);
        string memory id = Strings.toString(seatId);
        Pool pool = _pools[seatId];
        string memory label = pool == Pool.Zeroth ? "Zeroth" : pool == Pool.Individual ? "Individual" : "Organisation";
        uint256 count = pointers[seatId].length;
        string memory digest =
            count == 0 ? "" : Strings.toHexString(uint256(keccak256(bytes(pointers[seatId][count - 1]))), 32);

        return string.concat(
            'data:application/json;utf8,{"name":"Sovereign Seat ',
            id,
            '","description":"A soulbound D@ seat.","attributes":[{"trait_type":"Pool","value":"',
            label,
            '"},{"trait_type":"Anchors","value":',
            Strings.toString(count),
            '}],"latestPointerKeccak256":"',
            digest,
            '","image":"data:image/svg+xml;base64,',
            Base64.encode(bytes(_badge(id, label))),
            '"}'
        );
    }

    function _badge(string memory id, string memory label) private pure returns (string memory) {
        return string.concat(
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 360 224">',
            '<rect width="360" height="224" fill="#eceadf"/>',
            '<g fill="#141414"><path d="M19 19h328v192H19z"/>',
            '<path d="M13 13h328v192H13z" fill="#f7f5ee" stroke="#141414" stroke-width="2"/>',
            '<path d="M13 59h328v2H13zm0 99h328v2H13z"/>',
            '<path d="M285 72l9 28 28 9-28 9-9 28-9-28-28-9 28-9z" fill="#b33d28"/>',
            '<g font-family="monospace" font-size="16">',
            '<text x="30" y="43">D@ / SOVEREIGN SEAT</text>',
            '<text x="30" y="132" font-size="68">#',
            id,
            '</text><text x="30" y="188">',
            label,
            '</text><text x="222" y="188">49 / 2 / 49</text></g></g></svg>'
        );
    }
}
