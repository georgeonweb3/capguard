// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";

interface IETHRegistrar {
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
    function commitmentAt(bytes32 commitment) external view returns (uint64);
    function MIN_COMMITMENT_AGE() external view returns (uint64);
    function MAX_COMMITMENT_AGE() external view returns (uint64);
}

/// @notice Re-commits the ENS registration if the original commitment is
/// missing or expired (proxies already deployed by ENSSetup). Updates
/// ens-pending.json commitTimestamp.
contract ENSRecommit is Script {
    address internal constant ETH_REGISTRAR = 0xa4449a0dD2b83007553D9b1d28b583A46A805a30;

    function run() external {
        string memory pending = vm.readFile("./deployments/ens-pending.json");
        string memory label = vm.parseJsonString(pending, ".label");
        bytes32 secret = vm.parseJsonBytes32(pending, ".secret");
        address subregistry = vm.parseJsonAddress(pending, ".subregistry");
        address resolver = vm.parseJsonAddress(pending, ".resolver");
        uint64 duration = uint64(vm.parseJsonUint(pending, ".duration"));

        uint256 pk = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(pk);
        IETHRegistrar registrar = IETHRegistrar(ETH_REGISTRAR);

        bytes32 commitment =
            registrar.makeCommitment(label, deployer, secret, subregistry, resolver, duration, bytes32(0));
        uint64 t0 = registrar.commitmentAt(commitment);
        uint64 maxAge = registrar.MAX_COMMITMENT_AGE();
        console.log("commitmentAt:", t0);
        console.log("maxCommitmentAge:", maxAge);
        console.log("now:", block.timestamp);

        bool usable = t0 != 0 && block.timestamp < uint256(t0) + maxAge;
        if (usable) {
            console.log("existing commitment still usable; nothing to do");
            return;
        }

        vm.startBroadcast(pk);
        registrar.commit(commitment);
        vm.stopBroadcast();

        string memory json = "ensPending";
        vm.serializeString(json, "label", label);
        vm.serializeBytes32(json, "secret", secret);
        vm.serializeAddress(json, "subregistry", subregistry);
        vm.serializeAddress(json, "resolver", resolver);
        vm.serializeUint(json, "duration", duration);
        vm.serializeUint(json, "minCommitmentAge", registrar.MIN_COMMITMENT_AGE());
        string memory out = vm.serializeUint(json, "commitTimestamp", block.timestamp);
        vm.writeJson(out, "./deployments/ens-pending.json");
        console.log("recommitted");
    }
}
