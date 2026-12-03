// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {Currency} from "v4-core/src/types/Currency.sol";

interface IETHRegistrar {
    function register(
        string calldata label,
        address owner,
        bytes32 secret,
        address subregistry,
        address resolver,
        uint64 duration,
        address paymentToken,
        bytes32 referrer
    ) external returns (uint256 tokenId);
}

interface IPermissionedRegistry {
    function register(
        string calldata label,
        address owner,
        address subregistry,
        address resolver,
        uint256 roleBitmap,
        uint64 expiry
    ) external returns (uint256 tokenId);
}

interface IPermissionedResolver {
    function setAddr(bytes32 node, address addr_) external;
    function setText(bytes32 node, string calldata key, string calldata value) external;
    function authorizeTextRoles(bytes calldata toName, string calldata key, address account, bool grant)
        external
        returns (bool);
}

interface IUniversalResolverV2 {
    function resolve(bytes calldata name, bytes calldata data) external view returns (bytes memory result, address resolver);
}

interface IMandateRegistry {
    function mandateHash(address agent, Currency currency) external view returns (bytes32);
}

/// @notice ENSv2 phase B: reveal registration, create the agent subname in
/// the own subregistry, publish mandate records, delegate one text key via
/// EAC, and verify live resolution through UniversalResolverV2.
contract ENSRegister is Script {
    address internal constant ETH_REGISTRAR = 0xa4449a0dD2b83007553D9b1d28b583A46A805a30;
    address internal constant MOCK_USDC = 0xD3322B29a7BdEe707D1684676f149bf41Aa3422f;
    address internal constant UNIVERSAL_RESOLVER = 0x85eDf8B6b7D4211e2b07AA687506B746357B92cf;
    // Mandate Owner ops key (George's main wallet): delegated exactly one
    // text key (capguard.mandate) on the agent name via EAC.
    address internal constant DELEGATE = 0xfFDd2f83555c64d1CaA17f5646C08b80013ED38b;

    function _namehash(string memory name) internal pure returns (bytes32 node) {
        // Split on '.' and fold labelhashes right-to-left.
        bytes memory b = bytes(name);
        bytes32[] memory hashes = new bytes32[](8);
        uint256 count = 0;
        uint256 start = 0;
        for (uint256 i = 0; i <= b.length; i++) {
            if (i == b.length || b[i] == ".") {
                bytes memory label = new bytes(i - start);
                for (uint256 j = 0; j < i - start; j++) label[j] = b[start + j];
                hashes[count++] = keccak256(label);
                start = i + 1;
            }
        }
        node = bytes32(0);
        for (uint256 i = count; i > 0; i--) {
            node = keccak256(abi.encodePacked(node, hashes[i - 1]));
        }
    }

    function _dnsEncode(string memory name) internal pure returns (bytes memory out) {
        bytes memory b = bytes(name);
        uint256 start = 0;
        for (uint256 i = 0; i <= b.length; i++) {
            if (i == b.length || b[i] == ".") {
                uint256 len = i - start;
                out = abi.encodePacked(out, bytes1(uint8(len)));
                for (uint256 j = 0; j < len; j++) out = abi.encodePacked(out, b[start + j]);
                start = i + 1;
            }
        }
        out = abi.encodePacked(out, bytes1(0));
    }

    function _subnameBitmap() internal pure returns (uint256) {
        uint256 base = (1 << 20) | (1 << 24) | (1 << 28); // SET_SUBREGISTRY, SET_RESOLVER, CAN_TRANSFER
        return base | (base << 128);
    }

    function run() external {
        string memory pending = vm.readFile("./deployments/ens-pending.json");
        string memory label = vm.parseJsonString(pending, ".label");
        bytes32 secret = vm.parseJsonBytes32(pending, ".secret");
        address subregistry = vm.parseJsonAddress(pending, ".subregistry");
        address resolver = vm.parseJsonAddress(pending, ".resolver");
        uint64 duration = uint64(vm.parseJsonUint(pending, ".duration"));

        string memory dep = vm.readFile("./deployments/sepolia.json");
        address vault = vm.parseJsonAddress(dep, ".vault");
        address hook = vm.parseJsonAddress(dep, ".hook");
        address registry = vm.parseJsonAddress(dep, ".registry");
        address usdc = vm.parseJsonAddress(dep, ".usdc");
        bytes32 poolId = vm.parseJsonBytes32(dep, ".poolId");

        uint256 pk = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(pk);

        string memory parentName = string.concat(label, ".eth");
        string memory agentName = string.concat("agent.", parentName);
        bytes32 parentNode = _namehash(parentName);
        bytes32 agentNode = _namehash(agentName);

        bytes32 mHash = IMandateRegistry(registry).mandateHash(deployer, Currency.wrap(usdc));
        string memory mandateJson = string.concat(
            '{"agent":"',
            vm.toString(deployer),
            '","vault":"',
            vm.toString(vault),
            '","hook":"',
            vm.toString(hook),
            '","registry":"',
            vm.toString(registry),
            '","poolId":"',
            vm.toString(poolId),
            '","perTradeCapMUSDC":100,"dailyCapMUSDC":250,"mandateHash":"',
            vm.toString(mHash),
            '","chain":"ethereum:sepolia"}'
        );

        vm.startBroadcast(pk);

        uint256 tokenId = IETHRegistrar(ETH_REGISTRAR).register(
            label, deployer, secret, subregistry, resolver, duration, MOCK_USDC, bytes32(0)
        );
        console.log("registered tokenId:", tokenId);

        uint64 subExpiry = uint64(block.timestamp) + duration - 1 days;
        IPermissionedRegistry(subregistry).register(
            "agent", deployer, address(0), resolver, _subnameBitmap(), subExpiry
        );
        console.log("agent subname registered");

        IPermissionedResolver r = IPermissionedResolver(resolver);
        r.setAddr(parentNode, vault);
        r.setAddr(agentNode, vault);
        r.setText(parentNode, "capguard.mandate", mandateJson);
        r.setText(agentNode, "capguard.mandate", mandateJson);
        r.setText(agentNode, "capguard.accepts", "hedera:testnet HBAR, ethereum:sepolia mUSDC");
        r.setText(agentNode, "capguard.audit", "pending: HCS decision topic lands Dec 4");
        r.setText(agentNode, "capguard.x402", "pending: risk-check endpoint lands Dec 4");
        r.authorizeTextRoles(_dnsEncode(agentName), "capguard.mandate", DELEGATE, true);
        console.log("records set; EAC delegation granted");

        vm.stopBroadcast();

        // Verify live resolution through the Universal Resolver.
        bytes memory dns = _dnsEncode(agentName);
        (bytes memory addrRes,) = IUniversalResolverV2(UNIVERSAL_RESOLVER).resolve(
            dns, abi.encodeWithSignature("addr(bytes32)", agentNode)
        );
        address resolved = abi.decode(addrRes, (address));
        console.log("resolved addr:", resolved);
        require(resolved == vault, "addr resolution mismatch");

        (bytes memory textRes,) = IUniversalResolverV2(UNIVERSAL_RESOLVER).resolve(
            dns, abi.encodeWithSignature("text(bytes32,string)", agentNode, "capguard.mandate")
        );
        string memory resolvedText = abi.decode(textRes, (string));
        console.log("resolved capguard.mandate:", resolvedText);
        require(keccak256(bytes(resolvedText)) == keccak256(bytes(mandateJson)), "text resolution mismatch");

        string memory json = "ens";
        vm.serializeString(json, "name", parentName);
        vm.serializeString(json, "agentName", agentName);
        vm.serializeAddress(json, "subregistry", subregistry);
        vm.serializeAddress(json, "resolver", resolver);
        vm.serializeUint(json, "tokenId", tokenId);
        vm.serializeAddress(json, "delegate", DELEGATE);
        string memory out = vm.serializeString(json, "mandateJson", mandateJson);
        vm.writeJson(out, "./deployments/ens.json");
        console.log("ENS DONE:", agentName);
    }
}
