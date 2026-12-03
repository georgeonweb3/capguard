// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20Hts {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

interface IHtsPrecompile {
    function associateToken(address account, address token) external returns (int64 responseCode);
}

/// @title CapGuardPool
/// @notice Minimal constant-product pool for two HTS tokens on Hedera EVM.
/// This is CapGuard's fallback DeFi venue if SaucerSwap testnet execution
/// fails: the Smartest DeFi Agent brief explicitly allows building your own
/// protocol. Deliberately small: no LP token (internal share accounting),
/// 0.3% fee retained in reserves, exact-input swaps only.
///
/// Hedera note: HTS tokens expose an ERC20 interface at the token address,
/// but accounts (including this contract) must be associated with a token
/// before they can hold it. `associate` calls the HTS precompile
/// (0x167) once per token after deployment.
contract CapGuardPool {
    address internal constant HTS_PRECOMPILE = address(0x167);
    int64 internal constant SUCCESS = 22;

    IERC20Hts public immutable tokenA;
    IERC20Hts public immutable tokenB;
    address public immutable owner;

    uint256 public reserveA;
    uint256 public reserveB;
    uint256 public totalShares;
    mapping(address => uint256) public sharesOf;

    event LiquidityAdded(address indexed provider, uint256 amountA, uint256 amountB, uint256 shares);
    event LiquidityRemoved(address indexed provider, uint256 amountA, uint256 amountB, uint256 shares);
    event Swap(address indexed trader, address indexed tokenIn, uint256 amountIn, uint256 amountOut);
    event Associated(address indexed token, int64 responseCode);

    error NotOwner();
    error InvalidToken();
    error InsufficientLiquidity();
    error Slippage(uint256 amountOut, uint256 minOut);
    error TransferFailed();
    error ZeroAmount();

    constructor(address _tokenA, address _tokenB, address _owner) {
        tokenA = IERC20Hts(_tokenA);
        tokenB = IERC20Hts(_tokenB);
        owner = _owner;
    }

    function associate(address token) external {
        if (msg.sender != owner) revert NotOwner();
        int64 rc = IHtsPrecompile(HTS_PRECOMPILE).associateToken(address(this), token);
        emit Associated(token, rc);
    }

    function addLiquidity(uint256 amountA, uint256 amountB) external returns (uint256 shares) {
        if (amountA == 0 || amountB == 0) revert ZeroAmount();
        if (!tokenA.transferFrom(msg.sender, address(this), amountA)) revert TransferFailed();
        if (!tokenB.transferFrom(msg.sender, address(this), amountB)) revert TransferFailed();

        if (totalShares == 0) {
            shares = _sqrt(amountA * amountB);
        } else {
            uint256 sharesA = amountA * totalShares / reserveA;
            uint256 sharesB = amountB * totalShares / reserveB;
            shares = sharesA < sharesB ? sharesA : sharesB;
        }
        if (shares == 0) revert InsufficientLiquidity();

        reserveA += amountA;
        reserveB += amountB;
        totalShares += shares;
        sharesOf[msg.sender] += shares;
        emit LiquidityAdded(msg.sender, amountA, amountB, shares);
    }

    function removeLiquidity(uint256 shares) external returns (uint256 amountA, uint256 amountB) {
        if (shares == 0 || shares > sharesOf[msg.sender]) revert ZeroAmount();
        amountA = shares * reserveA / totalShares;
        amountB = shares * reserveB / totalShares;
        sharesOf[msg.sender] -= shares;
        totalShares -= shares;
        reserveA -= amountA;
        reserveB -= amountB;
        if (!tokenA.transfer(msg.sender, amountA)) revert TransferFailed();
        if (!tokenB.transfer(msg.sender, amountB)) revert TransferFailed();
        emit LiquidityRemoved(msg.sender, amountA, amountB, shares);
    }

    function getAmountOut(address tokenIn, uint256 amountIn) public view returns (uint256) {
        (uint256 reserveIn, uint256 reserveOut) = _reserves(tokenIn);
        if (reserveIn == 0 || reserveOut == 0) return 0;
        uint256 amountInWithFee = amountIn * 997;
        return amountInWithFee * reserveOut / (reserveIn * 1000 + amountInWithFee);
    }

    function swap(address tokenIn, uint256 amountIn, uint256 minOut, address to) external returns (uint256 amountOut) {
        if (amountIn == 0) revert ZeroAmount();
        amountOut = getAmountOut(tokenIn, amountIn);
        if (amountOut == 0) revert InsufficientLiquidity();
        if (amountOut < minOut) revert Slippage(amountOut, minOut);

        bool aIn = tokenIn == address(tokenA);
        IERC20Hts inToken = aIn ? tokenA : tokenB;
        IERC20Hts outToken = aIn ? tokenB : tokenA;

        if (!inToken.transferFrom(msg.sender, address(this), amountIn)) revert TransferFailed();
        if (!outToken.transfer(to, amountOut)) revert TransferFailed();

        if (aIn) {
            reserveA += amountIn;
            reserveB -= amountOut;
        } else {
            reserveB += amountIn;
            reserveA -= amountOut;
        }
        emit Swap(msg.sender, tokenIn, amountIn, amountOut);
    }

    function _reserves(address tokenIn) internal view returns (uint256 reserveIn, uint256 reserveOut) {
        if (tokenIn == address(tokenA)) return (reserveA, reserveB);
        if (tokenIn == address(tokenB)) return (reserveB, reserveA);
        revert InvalidToken();
    }

    function _sqrt(uint256 x) internal pure returns (uint256 y) {
        if (x == 0) return 0;
        y = x;
        uint256 z = (x + 1) / 2;
        while (z < y) {
            y = z;
            z = (x / z + z) / 2;
        }
    }
}
