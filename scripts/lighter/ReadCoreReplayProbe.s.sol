// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.0;

import {console} from 'forge-std/console.sol';
import {LighterReadCoreShim, ReadCoreMarketInfo} from './LighterReadCoreShim.sol';

/**
 * @title ReadCoreReplayProbe
 * @notice Read-only check of the READ_CORE replay against the node (no broadcast, sends nothing):
 * installs the shim for market 0, the ETH source's market, from the node's answer, reads it through
 * the replay like LighterCorePriceSource does and returns the decoded `indexPrice`.
 *
 *   forge script scripts/lighter/ReadCoreReplayProbe.s.sol \
 *     --fork-url https://evm-rpc.devnet.lighterevm.axiom.xyz
 */
contract ReadCoreReplayProbe is LighterReadCoreShim {
  uint16 internal constant ETH_MARKET_ID = 0;
  /// @dev LighterCorePriceSource.MIN_READ_GAS_STIPEND: the least gas a source forwards to a read.
  uint256 internal constant READ_STIPEND = 25_000;

  function run() external returns (uint64 indexPrice) {
    require(
      READ_CORE.code.length == 0,
      'probe: READ_CORE has code on this chain, nothing to replay'
    );
    uint16[] memory ids = new uint16[](1);
    ids[0] = ETH_MARKET_ID;
    _installReadCoreReplay(ids);

    bytes memory input = _readCoreMarketInfoInput(ETH_MARKET_ID);
    uint256 before = gasleft();
    (bool ok, bytes memory ret) = READ_CORE.staticcall{gas: READ_STIPEND}(input);
    uint256 used = before - gasleft();
    require(ok, 'probe: the read through the replay failed');
    require(
      keccak256(ret) == keccak256(_readCoreAnswerAddress(input).code),
      'probe: the replay did not return the fetched answer'
    );
    (bool found, bytes memory data) = abi.decode(ret, (bool, bytes));
    require(found && data.length == 416, 'probe: not a market-info answer');
    ReadCoreMarketInfo memory info = abi.decode(data, (ReadCoreMarketInfo));
    require(info.marketType == 0 && info.indexPrice > 0, 'probe: market 0 is not a priced perp');
    indexPrice = info.indexPrice;

    // Any other input fails, as on an unrecorded input the replay must.
    (bool other, bytes memory otherRet) = READ_CORE.staticcall{gas: READ_STIPEND}(
      _readCoreMarketInfoInput(1)
    );
    require(!other && otherRet.length == 0, 'probe: the replay answered an unrecorded input');

    console.log('chain', block.chainid, 'block', block.number);
    console.log('replayed answer bytes', ret.length);
    console.log('gas from the caller', used);
    console.log('marketType', info.marketType);
    console.log('indexPrice', info.indexPrice);
    console.log('markPrice', info.markPrice);
    console.log('lastFundingRoundTimestamp', info.lastFundingRoundTimestamp);
    console.log('market 1 (not recorded) fails without data', !other);
  }
}
