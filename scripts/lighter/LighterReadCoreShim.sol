// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.0;

import {Script} from 'forge-std/Script.sol';

/// @dev READ_CORE market info (selector 0x0005): the `data` of a `found` answer, 13 words.
struct ReadCoreMarketInfo {
  uint8 marketType;
  uint32 baseAssetId;
  uint32 quoteAssetId;
  uint32 takerFee;
  uint32 makerFee;
  uint64 minBaseAmount;
  uint64 minQuoteAmount;
  uint32 liquidationFee;
  uint64 indexPrice;
  uint64 markPrice;
  uint32 quoteMultiplier;
  int64 fundingRatePrefixSum;
  uint64 lastFundingRoundTimestamp;
}

/// @dev A READ_CORE market-info input: `0x0005` followed by the two market id bytes, nothing else.
function isReadCoreMarketInfoInput(bytes memory input) pure returns (bool) {
  return input.length == 4 && uint16(bytes2(input)) == 0x0005;
}

/// @dev Where the replay keeps the answer to `input`, as code. The address is a hash of the input:
/// no transaction can deploy there (CREATE and CREATE2 addresses are hashes of other preimages), so
/// code at it was etched by the installer.
function readCoreAnswerAddress(bytes memory input) pure returns (address) {
  return address(uint160(uint256(keccak256(abi.encode('lumina.read-core-replay', input)))));
}

/**
 * @title ReadCoreReplay
 * @notice Stands in for the READ_CORE precompile in forge's local EVM: for exactly a recorded input
 * it returns exactly the recorded answer; any other input fails like the precompile does
 * (`invalid()`: no return data, all forwarded gas used).
 * @dev Etched at READ_CORE by `LighterReadCoreShim`, never deployed (no constructor, no
 * immutables). It reads no storage: a fork can carry storage at READ_CORE that no install wrote
 * (a mock whose code a proxy hides), and no word of it may pass for an answer. Only a market-info
 * input is looked up at all; it is recorded when its answer address has code. One EXTCODECOPY reads
 * a 512-byte answer, where 17 SLOADs would cost more than the precompile.
 */
contract ReadCoreReplay {
  /// @dev Gas burnt in this frame per read, calibrated so that with the CALL around it a read costs
  /// the caller about 18,700 gas when READ_CORE is warm and 21,300 when it is cold (EIP-2929, first
  /// touch in a transaction): the precompile's flat 20,000 within 10% either way.
  uint256 internal constant READ_GAS = 17_925;

  fallback() external {
    uint256 start = gasleft();
    bytes memory input = msg.data;
    if (!isReadCoreMarketInfoInput(input)) {
      assembly ('memory-safe') {
        invalid()
      }
    }
    bytes memory data = readCoreAnswerAddress(input).code;
    if (data.length == 0) {
      assembly ('memory-safe') {
        invalid()
      }
    }
    // A read forwarded too little gas runs out here and fails, as the precompile does.
    while (start - gasleft() < READ_GAS) {}
    assembly ('memory-safe') {
      return(add(data, 0x20), mload(data))
    }
  }
}

/**
 * @title LighterReadCoreShim
 * @notice On the Lighter EVM, READ_CORE (`0x6600…0000`) is a precompile: `eth_getCode` is empty and
 * only the node's `eth_call` executes it. forge's local EVM on a fork of that chain sees no code
 * there, so every price read reverts locally. `_installReadCoreReplay` fetches the node's answer
 * for each market id (`eth_call` at "latest") and etches `ReadCoreReplay` at READ_CORE, so local
 * checks decode the real answer. Where READ_CORE already has code (the Anvil harness etches a mock)
 * it does nothing.
 *
 * Cheatcodes only (`vm.rpc`, `vm.etch`): no call and no CREATE, so nothing it does can end up in a
 * broadcast. Install before `vm.startBroadcast`; broadcast transactions run on the node,
 * against the real precompile.
 */
abstract contract LighterReadCoreShim is Script {
  address internal constant READ_CORE = 0x6600000000000000000000000000000000000000;
  uint16 internal constant READ_CORE_MARKET_INFO = 0x0005;

  /// @dev Replays the node's market-info answers for `marketIds`, unless READ_CORE has code.
  function _installReadCoreReplay(uint16[] memory marketIds) internal {
    if (READ_CORE.code.length > 0) return;
    bytes[] memory inputs = new bytes[](marketIds.length);
    bytes[] memory answers = new bytes[](marketIds.length);
    for (uint256 i = 0; i < marketIds.length; i++) {
      inputs[i] = _readCoreMarketInfoInput(marketIds[i]);
      answers[i] = _fetchReadCoreAnswer(inputs[i]);
    }
    _installReadCoreAnswers(inputs, answers);
  }

  /// @dev The node's answer to `input` (needs the active fork's node). Virtual so that tests can
  /// answer without one.
  function _fetchReadCoreAnswer(bytes memory input) internal virtual returns (bytes memory) {
    return vm.rpc('eth_call', _readCoreEthCallParams(input));
  }

  /// @dev Etches the replay at READ_CORE and records `answers[i]` for `inputs[i]`. Answers recorded
  /// earlier stay; recording an input again replaces its answer.
  function _installReadCoreAnswers(bytes[] memory inputs, bytes[] memory answers) internal {
    require(inputs.length == answers.length, 'READ_CORE replay: one answer per input');
    for (uint256 i = 0; i < inputs.length; i++) {
      require(isReadCoreMarketInfoInput(inputs[i]), 'READ_CORE replay: not a market-info input');
      // The precompile answers a market-info input with at least 96 bytes: an empty answer means
      // the node has no READ_CORE (and empty code would not count as recorded).
      require(answers[i].length > 0, 'READ_CORE replay: the node returned no answer');
    }
    vm.etch(READ_CORE, type(ReadCoreReplay).runtimeCode);
    for (uint256 i = 0; i < inputs.length; i++) {
      vm.etch(readCoreAnswerAddress(inputs[i]), answers[i]);
    }
  }

  /// @dev `0x0005` followed by the two market id bytes.
  function _readCoreMarketInfoInput(uint16 marketId) internal pure returns (bytes memory) {
    return abi.encodePacked(READ_CORE_MARKET_INFO, marketId);
  }

  function _readCoreEthCallParams(bytes memory input) internal pure returns (string memory) {
    return
      string.concat(
        '[{"to":"',
        vm.toString(READ_CORE),
        '","data":"',
        vm.toString(input),
        '"},"latest"]'
      );
  }

  function _readCoreAnswerAddress(bytes memory input) internal pure returns (address) {
    return readCoreAnswerAddress(input);
  }
}
