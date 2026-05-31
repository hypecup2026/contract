// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IERC20 {
    function transfer(address to, uint256 value) external returns (bool);
    function transferFrom(address from, address to, uint256 value) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

/**
 * @title WorldCupPoolBetting
 * @notice Prediction pool contract using custom ERC20 token $HYCUP (HyperCup Token).
 */
contract WorldCupPoolBetting {
    address public owner;
    IERC20 public betToken;

    // 2026 World Cup has 48 teams. Valid team IDs are 1 to 48.
    uint256 public constant MIN_TEAM_ID = 1;
    uint256 public constant MAX_TEAM_ID = 48;

    uint256 public totalPool;
    uint256 public winningTeamId;
    bool public isFinished;
    bool public isStopped;

    mapping(uint256 => uint256) public totalBetPerTeam;
    mapping(address => mapping(uint256 => uint256)) public userBetPerTeam;
    mapping(address => bool) public userClaimed;

    event BetPlaced(address indexed user, uint256 indexed teamId, uint256 amount);
    event WinnerDeclared(uint256 indexed teamId, uint256 totalWinnerBets, uint256 totalPoolAmount);
    event RewardClaimed(address indexed user, uint256 payout);
    event BettingStopped();
    event BettingResumed();
    event PoolWithdrawnByOwner(uint256 amount);

    modifier onlyOwner() {
        require(msg.sender == owner, "Not owner");
        _;
    }

    constructor(address _betToken) {
        require(_betToken != address(0), "Invalid token address");
        owner = msg.sender;
        betToken = IERC20(_betToken);
    }

    function bet(uint256 teamId, uint256 amount) external {
        require(!isStopped, "Betting is stopped");
        require(!isFinished, "Tournament already finished");
        require(teamId >= MIN_TEAM_ID && teamId <= MAX_TEAM_ID, "Invalid team ID");
        require(amount > 0, "Amount must be greater than 0");

        // Transfer tokens from user to contract
        require(betToken.transferFrom(msg.sender, address(this), amount), "Token transfer failed");

        userBetPerTeam[msg.sender][teamId] += amount;
        totalBetPerTeam[teamId] += amount;
        totalPool += amount;

        emit BetPlaced(msg.sender, teamId, amount);
    }

    function declareWinner(uint256 teamId) external onlyOwner {
        require(!isFinished, "Winner already declared");
        require(teamId >= MIN_TEAM_ID && teamId <= MAX_TEAM_ID, "Invalid team ID");

        winningTeamId = teamId;
        isFinished = true;
        isStopped = true;

        emit WinnerDeclared(teamId, totalBetPerTeam[teamId], totalPool);
    }

    function claim() external {
        require(isFinished, "Tournament not finished yet");
        require(!userClaimed[msg.sender], "Reward already claimed");

        uint256 userBet = userBetPerTeam[msg.sender][winningTeamId];
        require(userBet > 0, "No winning bet placed");

        uint256 totalWinningBets = totalBetPerTeam[winningTeamId];
        require(totalWinningBets > 0, "Total winning bets is zero (safety check)");

        // payout = (userBet * totalPool) / totalWinningBets
        uint256 payout = (userBet * totalPool) / totalWinningBets;

        userClaimed[msg.sender] = true;
        require(betToken.transfer(msg.sender, payout), "Token payout failed");

        emit RewardClaimed(msg.sender, payout);
    }

    function stopBetting() external onlyOwner {
        require(!isStopped, "Already stopped");
        isStopped = true;
        emit BettingStopped();
    }

    function resumeBetting() external onlyOwner {
        require(!isFinished, "Cannot resume, finished");
        require(isStopped, "Not stopped");
        isStopped = false;
        emit BettingResumed();
    }

    // Emergency withdrawal in case no one bets on the winning team, or for migration
    function withdrawDeadPool() external onlyOwner {
        require(isFinished, "Tournament not finished");
        require(totalBetPerTeam[winningTeamId] == 0, "Winning team has bets, use claim");
        
        uint256 contractBalance = betToken.balanceOf(address(this));
        require(contractBalance > 0, "No funds to withdraw");
        
        require(betToken.transfer(owner, contractBalance), "Token transfer failed");
        emit PoolWithdrawnByOwner(contractBalance);
    }

    // Allow owner change
    function transferOwnership(address newOwner) external onlyOwner {
        require(newOwner != address(0), "Invalid new owner");
        owner = newOwner;
    }

    /**
     * @notice Helper function to retrieve entire pool state in a single RPC query.
     * @param user The address of the user to fetch bets for.
     */
    function getPoolState(address user) external view returns (
        uint256 contractTotalPool,
        uint256 contractWinningTeamId,
        bool contractIsFinished,
        bool contractIsStopped,
        uint256[] memory totalBets,
        uint256[] memory userBets,
        bool isUserClaimed
    ) {
        contractTotalPool = totalPool;
        contractWinningTeamId = winningTeamId;
        contractIsFinished = isFinished;
        contractIsStopped = isStopped;

        totalBets = new uint256[](MAX_TEAM_ID + 1);
        userBets = new uint256[](MAX_TEAM_ID + 1);
        for (uint256 i = MIN_TEAM_ID; i <= MAX_TEAM_ID; i++) {
            totalBets[i] = totalBetPerTeam[i];
            if (user != address(0)) {
                userBets[i] = userBetPerTeam[user][i];
            }
        }
        if (user != address(0)) {
            isUserClaimed = userClaimed[user];
        }
    }
}
