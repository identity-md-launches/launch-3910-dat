// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {MerkleProof} from "@openzeppelin/contracts/utils/cryptography/MerkleProof.sol";
import {DatRegistry} from "./DatRegistry.sol";
import {SeatTerms} from "./SeatTerms.sol";

/// @notice Two independent, one-time entitlements. A seat exit never restores an entitlement.
contract DatMerkleHomecoming is SeatTerms {
    bytes32 public immutable individualsMerkleRoot;
    bytes32 public immutable orgsMerkleRoot;
    DatRegistry public immutable registry;

    mapping(address => bool) public claimedIndividual;
    mapping(address => bool) public claimedOrg;
    uint256 public claimedIndividuals;
    uint256 public claimedOrgs;

    error InvalidRoot();
    error PoolFull();
    error AlreadyClaimed();
    error InvalidProof();

    event RegistryCreated(address indexed registry, address indexed zerothHolder);
    event SeatClaimed(address indexed account, uint256 indexed seatId, DatRegistry.Pool indexed pool);

    /// @dev Deploy both sides of the immutable binding in one transaction. No outside calls
    /// or predicted addresses are needed to allocate the initial seats.
    constructor(bytes32 individualsRoot, bytes32 orgsRoot, address holder) SeatTerms(holder) {
        if (individualsRoot == bytes32(0) || orgsRoot == bytes32(0)) revert InvalidRoot();
        individualsMerkleRoot = individualsRoot;
        orgsMerkleRoot = orgsRoot;
        registry = new DatRegistry(address(this), holder);
        emit RegistryCreated(address(registry), holder);
    }

    function zerothAllocated() external pure returns (uint256) {
        return MAX_ZEROTH;
    }

    /// @notice Lifetime issuance, including exited seats.
    function totalSeatsIssued() public view returns (uint256) {
        return claimedIndividuals + MAX_ZEROTH + claimedOrgs;
    }

    function claimIndividual(bytes32[] calldata proof) external returns (uint256 seatId) {
        if (claimedIndividuals >= MAX_INDIVIDUALS) revert PoolFull();
        if (claimedIndividual[msg.sender]) revert AlreadyClaimed();
        _verify(individualsMerkleRoot, proof);

        claimedIndividual[msg.sender] = true;
        ++claimedIndividuals;
        return _issue(DatRegistry.Pool.Individual);
    }

    function claimOrg(bytes32[] calldata proof) external returns (uint256 seatId) {
        if (claimedOrgs >= MAX_ORGS) revert PoolFull();
        if (claimedOrg[msg.sender]) revert AlreadyClaimed();
        _verify(orgsMerkleRoot, proof);

        claimedOrg[msg.sender] = true;
        ++claimedOrgs;
        return _issue(DatRegistry.Pool.Organisation);
    }

    function _verify(bytes32 root, bytes32[] calldata proof) private view {
        bytes32 leaf = keccak256(abi.encodePacked(msg.sender));
        if (!MerkleProof.verifyCalldata(proof, root, leaf)) revert InvalidProof();
    }

    function _issue(DatRegistry.Pool pool) private returns (uint256 seatId) {
        uint256 expected = totalSeatsIssued();
        assert(claimedIndividuals <= MAX_INDIVIDUALS && claimedOrgs <= MAX_ORGS && expected <= MAX_SEATS);
        seatId = registry.mintSeat(msg.sender, pool);
        // Seat IDs are consecutive across pools, even when earlier seats were burned.
        assert(seatId == expected);
        emit SeatClaimed(msg.sender, seatId, pool);
    }
}
