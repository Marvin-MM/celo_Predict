// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/access/Ownable.sol";

interface IBinaryMarket {
    function resolve(bool outcome) external;
}

contract OracleAdapter is Ownable {
    event ResolutionRequested(bytes32 indexed questionId, address indexed market);
    event ResolutionFulfilled(bytes32 indexed questionId, bool outcome);

    mapping(bytes32 => address) public requests;
    mapping(address => bool) public authorizedRelayers;

    constructor() Ownable(msg.sender) {}

    function setRelayer(address relayer, bool authorized) external onlyOwner {
        authorizedRelayers[relayer] = authorized;
    }

    function requestResolution(bytes32 questionId) external {
        requests[questionId] = msg.sender;
        emit ResolutionRequested(questionId, msg.sender);
    }

    function fulfillResolution(bytes32 questionId, bool outcome) external {
        require(authorizedRelayers[msg.sender], "Not authorized relayer");
        address market = requests[questionId];
        require(market != address(0), "Request not found");
        
        IBinaryMarket(market).resolve(outcome);
        emit ResolutionFulfilled(questionId, outcome);
        delete requests[questionId];
    }
}
