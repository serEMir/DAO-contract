// SPDX-License-Identifier: SEE LICENSE IN LICENSE
pragma solidity ^0.8.18;

import {Test} from "forge-std/Test.sol";
import {MyGovernor} from "../src/MyGovernor.sol";
import {GovToken} from "../src/GovToken.sol";
import {TimeLock} from "../src/TimeLock.sol";
import {Box} from "../src/Box.sol";
import {console2} from "forge-std/console2.sol";

contract MyGovernorTest is Test {
    GovToken token;
    TimeLock timelock;
    MyGovernor governor;
    Box box;

    uint256 constant INITIAL_SUPPLY = 100e18;
    uint256 constant MIN_DELAY = 3600; // 1 hour after a vote passes
    uint256 constant VOTING_DELAY = 1 days / 12;
    uint256 constant VOTING_PERIOD = 1 weeks / 12;

    address public VOTER = makeAddr("voter");
    address[] propsers;
    address[] executors;

    uint256[] values;
    bytes[] calldatas;
    address[] targets;

    
    function setUp() public {
        token = new GovToken();
        token.mint(VOTER, INITIAL_SUPPLY);

        vm.startPrank(VOTER);
        token.delegate(VOTER);
        timelock = new TimeLock(MIN_DELAY, propsers, executors);
        governor = new MyGovernor(token, timelock);

        bytes32 proposerRole = timelock.PROPOSER_ROLE();
        bytes32 executorRole = timelock.EXECUTOR_ROLE();
        bytes32 adminRole = timelock.DEFAULT_ADMIN_ROLE();

        timelock.grantRole(proposerRole, address(governor));
        timelock.grantRole(executorRole, address(0));
        timelock.revokeRole(adminRole, VOTER);
        vm.stopPrank();

        box = new Box();
        box.transferOwnership(address(timelock));
    }

    function testCantUpdateBoxWithoutGovernance() external {
        vm.expectRevert();
        box.store(1);
    }

    function testGovernanceUpdatesBox() public {
        // 1. Propose a change
        uint256 valueToStore = 888;
        string memory description = "store 1 in Box";
        bytes memory encodedFunctionCall = abi.encodeWithSignature("store(uint256)", valueToStore);

        values.push(0);
        calldatas.push(encodedFunctionCall);
        targets.push(address(box));

        uint256 proposalId = governor.propose(targets, values, calldatas, description);

        console2.log("Proposal State:", uint256(governor.state(proposalId)));
        console2.log("Voting Delay:", VOTING_DELAY);

        vm.warp(block.timestamp + VOTING_DELAY + 1);
        vm.roll(block.number + VOTING_DELAY + 1);

        console2.log("Proposal State:", uint256(governor.state(proposalId)));

        // 2. Vote
        string memory reason = "cuz blue iguana is delicious";
        uint8 voteWay = 1; // voting yes

        vm.prank(VOTER);
        governor.castVoteWithReason(proposalId, voteWay, reason);

        vm.warp(block.timestamp + VOTING_PERIOD + 1);
        vm.roll(block.number + VOTING_PERIOD + 1);

        // 3. Queue the Tx
        bytes32 descriptionHash = keccak256(abi.encodePacked(description));
        governor.queue(targets, values, calldatas, descriptionHash);

        vm.warp(block.timestamp + MIN_DELAY + 1);
        vm.roll(block.number + MIN_DELAY + 1);

        // 4 Execute the Tx
        governor.execute(targets, values, calldatas, descriptionHash);

        console2.log("Box value: ", box.getNumber());
        assert(box.getNumber() == valueToStore);
    }
}