// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract Governance {
    // Stub for governance
    // In MVP, this might just be a multisig or simple voting
    
    event ProposalCreated(uint256 id, string description);
    event VoteCast(uint256 proposalId, address voter, bool support);

    function propose(string memory description) external {
        emit ProposalCreated(0, description);
    }

    function vote(uint256 proposalId, bool support) external {
        emit VoteCast(proposalId, msg.sender, support);
    }
}
