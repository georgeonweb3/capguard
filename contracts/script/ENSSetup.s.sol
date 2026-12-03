// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";

interface IVerifiableFactory {
    function deployProxy(address implementation, uint256 salt, bytes memory data) external returns (address);
}

interface IETHRegistrar {
    function isAvailable(string calldata label) external view returns (bool);
    function commit(bytes32 commitment) external;
    function makeCommitment(
        string calldata label,
        address owner,
        bytes32 secret,
        address subregistry,
        address resolver,
        uint64 duration,
        bytes32 referrer
    ) external pure returns (bytes32);
    function getRegisterPrice(string calldata label, uint64 duration, address paymentToken)
        external
        view
        returns (uint256 base, uint256 premium);
    function MIN_COMMITMENT_AGE() external view returns (uint64);
    function MIN_REGISTER_DURATION() external view returns (uint64);
}

interface IMockUSDC {
    function mint(address to, uint256 amount) external;
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

/// @notice ENSv2 phase A: deploy own UserRegistry + PermissionedResolver
/// proxies via VerifiableFactory, fund MockUSDC, commit the registration.
/// Phase B (ENSRegister.s.sol) reveals after MIN_COMMITMENT_AGE.
contract ENSSetup is Script {
    address internal constant ETH_REGISTRAR = 0xa4449a0dD2b83007553D9b1d28b583A46A805a30;
    address internal constant VERIFIABLE_FACTORY = 0x118Bc31A50d559F7015a8Da26d54B3b030CdB70F;
    address internal constant USER_REGISTRY_IMPL = 0x840Fa461059862Ea466A711E8C98c8dE732061C0;
    address internal constant PERMISSIONED_RESOLVER_IMPL = 0x7E4B2d59938930168024201752EE5503df402303;
    address internal constant MOCK_USDC = 0xD3322B29a7BdEe707D1684676f149bf41Aa3422f;

    function _registryBitmap() internal pure returns (uint256) {
        uint256 base = (1 << 0) // REGISTRAR
            | (1 << 4) // REGISTER_RESERVED
            | (1 << 8) // SET_PARENT
            | (1 << 12) // UNREGISTER
            | (1 << 16) // RENEW
            | (1 << 20) // SET_SUBREGISTRY
            | (1 << 24) // SET_RESOLVER
            | (1 << 28) // CAN_TRANSFER (admin via shift)
            | (1 << 36) // SET_URI
            | (1 << 124); // UPGRADE
        return base | (base << 128);
    }

    function _resolverBitmap() internal pure returns (uint256) {
        uint256 base = (1 << 0) // SET_ADDR
            | (1 << 4) // SET_TEXT
            | (1 << 8) // SET_CONTENTHASH
            | (1 << 12) // SET_PUBKEY
            | (1 << 16) // SET_ABI
            | (1 << 20) // SET_INTERFACE
            | (1 << 24) // SET_NAME
            | (1 << 28) // SET_ALIAS
            | (1 << 32) // CLEAR
            | (1 << 36) // SET_DATA
            | (1 << 124); // UPGRADE
        return base | (base << 128);
    }

    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(pk);
        IETHRegistrar registrar = IETHRegistrar(ETH_REGISTRAR);

        string[3] memory candidates = ["capguard-agent", "capguard-george", "capguardguard"];
        string memory label;
        for (uint256 i = 0; i < candidates.length; i++) {
            if (registrar.isAvailable(candidates[i])) {
                label = candidates[i];
                break;
            }
        }
        require(bytes(label).length > 0, "no candidate label available");
        console.log("label:", label);

        uint64 minDuration = registrar.MIN_REGISTER_DURATION();
        uint64 duration = 365 days;
        if (duration < minDuration) duration = minDuration;
        uint64 minAge = registrar.MIN_COMMITMENT_AGE();
        console.log("duration:", duration);
        console.log("minCommitmentAge:", minAge);

        (uint256 base, uint256 premium) = registrar.getRegisterPrice(label, duration, MOCK_USDC);
        console.log("price base:", base);
        console.log("price premium:", premium);

        bytes32 secret = keccak256(abi.encodePacked("capguard-ens-secret-v1", deployer));

        vm.startBroadcast(pk);

        address subregistry = IVerifiableFactory(VERIFIABLE_FACTORY).deployProxy(
            USER_REGISTRY_IMPL,
            uint256(keccak256("capguard-registry-v1")),
            abi.encodeWithSignature("initialize(address,uint256)", deployer, _registryBitmap())
        );
        console.log("subregistry:", subregistry);

        bytes[] memory noSetters = new bytes[](0);
        address resolver = IVerifiableFactory(VERIFIABLE_FACTORY).deployProxy(
            PERMISSIONED_RESOLVER_IMPL,
            uint256(keccak256("capguard-resolver-v1")),
            abi.encodeWithSignature("initialize(address,uint256,bytes[])", deployer, _resolverBitmap(), noSetters)
        );
        console.log("resolver:", resolver);

        IMockUSDC(MOCK_USDC).mint(deployer, 1e30);
        IMockUSDC(MOCK_USDC).approve(ETH_REGISTRAR, type(uint256).max);

        bytes32 commitment =
            registrar.makeCommitment(label, deployer, secret, subregistry, resolver, duration, bytes32(0));
        registrar.commit(commitment);

        vm.stopBroadcast();

        string memory json = "ensPending";
        vm.serializeString(json, "label", label);
        vm.serializeBytes32(json, "secret", secret);
        vm.serializeAddress(json, "subregistry", subregistry);
        vm.serializeAddress(json, "resolver", resolver);
        vm.serializeUint(json, "duration", duration);
        vm.serializeUint(json, "minCommitmentAge", minAge);
        string memory out = vm.serializeUint(json, "commitTimestamp", block.timestamp);
        vm.writeJson(out, "./deployments/ens-pending.json");
        console.log("commitment made; pending file written");
    }
}
