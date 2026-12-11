// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.0;

import 'forge-std/Test.sol';
import {LighterReadCoreShim, ReadCoreMarketInfo} from '../../scripts/lighter/LighterReadCoreShim.sol';
import {DeployLighterDevnet} from '../../scripts/lighter/DeployLighterDevnet.s.sol';
import {LighterMarketInput} from '../../src/deployments/inputs/LighterMarketInput.sol';
import {Roles, MarketConfig, DeployFlags, MarketReport} from '../../src/deployments/interfaces/IMarketReportTypes.sol';
import {AaveV3BatchOrchestration} from '../../src/deployments/projects/aave-v3-batched/AaveV3BatchOrchestration.sol';
import {AaveOracle} from '../../src/contracts/misc/AaveOracle.sol';
import {WETH9} from '../../src/contracts/dependencies/weth/WETH9.sol';
import {LighterTestUsdc, CodeHolder} from './LighterMarketInput.t.sol';

/// @dev Exposes the installer. The node is a table of recorded answers, so the install path runs
/// without a fork; `fetches` counts the node requests.
contract LighterReadCoreShimHarness is LighterReadCoreShim {
  mapping(bytes32 => bytes) internal _node;
  uint256 public fetches;

  function setNodeAnswer(bytes memory input, bytes memory answer) external {
    _node[keccak256(input)] = answer;
  }

  function install(uint16[] memory marketIds) external {
    _installReadCoreReplay(marketIds);
  }

  function installAnswers(bytes[] memory inputs, bytes[] memory answers) external {
    _installReadCoreAnswers(inputs, answers);
  }

  function marketInfoInput(uint16 marketId) external pure returns (bytes memory) {
    return _readCoreMarketInfoInput(marketId);
  }

  function ethCallParams(bytes memory input) external pure returns (string memory) {
    return _readCoreEthCallParams(input);
  }

  function answerAddress(bytes memory input) external pure returns (address) {
    return _readCoreAnswerAddress(input);
  }

  function _fetchReadCoreAnswer(
    bytes memory input
  ) internal override returns (bytes memory answer) {
    fetches++;
    answer = _node[keccak256(input)];
    require(answer.length > 0, 'harness: the node has no answer for this input');
  }
}

/// @dev A READ_CORE stand-in that is already there (the Anvil harness etches one).
contract ExistingReadCore {
  fallback(bytes calldata) external returns (bytes memory) {
    return abi.encode(true, bytes('existing'));
  }
}

/// @dev The storage layout of the Anvil harness's MockReadCore (lumina-oracle
/// contracts/lighter/test/MockReadCore.sol: `_markets` at slot 0, `_funding` at slot 1). A proxy
/// that hides the mock's code (eth_getCode 0x) still serves this storage, so a fork keeps it under
/// the replay.
contract MockReadCoreStorage {
  struct Market {
    bool exists;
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
  }

  struct MarketFunding {
    uint32 quoteMultiplier;
    int64 fundingRatePrefixSum;
    uint64 lastFundingRoundTimestamp;
  }

  mapping(uint16 => Market) private _markets;
  mapping(uint16 => MarketFunding) private _funding;

  function setMarket(uint16 id, uint64 indexPrice) external {
    _markets[id] = Market(true, 0, 1, 5, 20, 5, 1e6, 1e6, 50, indexPrice, indexPrice);
    _funding[id] = MarketFunding(1, 7, 1_796_936_400_000);
  }
}

contract DeployLighterDevnetShimHarness is DeployLighterDevnet {
  function setManifestJson(string memory json) external {
    _json = json;
  }

  function exposed_coreSourceMarketIds() external view returns (uint16[] memory) {
    return _coreSourceMarketIds();
  }
}

/// @dev Recorded answers, the harness and read helpers shared by the shim tests.
abstract contract LighterReadCoreShimFixtures is Test {
  address internal constant READ_CORE = 0x6600000000000000000000000000000000000000;
  uint256 internal constant FORWARDED_GAS = 50_000;

  /// @dev READ_CORE answers recorded on the devnet (lumina-oracle test/lighter/fixtures): market 0
  /// (ETH perp) and market 1 (BTC perp), `abi.encode(true, 13-field MarketInfo)`, 512 bytes.
  bytes internal constant ETH_ANSWER =
    hex'0000000000000000000000000000000000000000000000000000000000000001'
    hex'0000000000000000000000000000000000000000000000000000000000000040'
    hex'00000000000000000000000000000000000000000000000000000000000001a0'
    hex'0000000000000000000000000000000000000000000000000000000000000000'
    hex'0000000000000000000000000000000000000000000000000000000000000000'
    hex'0000000000000000000000000000000000000000000000000000000000000000'
    hex'00000000000000000000000000000000000000000000000000000000000001f4'
    hex'00000000000000000000000000000000000000000000000000000000000000c8'
    hex'0000000000000000000000000000000000000000000000000000000000000032'
    hex'0000000000000000000000000000000000000000000000000000000000989680'
    hex'0000000000000000000000000000000000000000000000000000000000002710'
    hex'0000000000000000000000000000000000000000000000000000000000023c65'
    hex'0000000000000000000000000000000000000000000000000000000000023c65'
    hex'0000000000000000000000000000000000000000000000000000000000000001'
    hex'000000000000000000000000000000000000000000000000000000002ed954d0'
    hex'000000000000000000000000000000000000000000000000000001a261c17c80';
  bytes internal constant BTC_ANSWER =
    hex'0000000000000000000000000000000000000000000000000000000000000001'
    hex'0000000000000000000000000000000000000000000000000000000000000040'
    hex'00000000000000000000000000000000000000000000000000000000000001a0'
    hex'0000000000000000000000000000000000000000000000000000000000000000'
    hex'0000000000000000000000000000000000000000000000000000000000000000'
    hex'0000000000000000000000000000000000000000000000000000000000000000'
    hex'00000000000000000000000000000000000000000000000000000000000001f4'
    hex'00000000000000000000000000000000000000000000000000000000000000c8'
    hex'0000000000000000000000000000000000000000000000000000000000000014'
    hex'0000000000000000000000000000000000000000000000000000000000989680'
    hex'0000000000000000000000000000000000000000000000000000000000002710'
    hex'0000000000000000000000000000000000000000000000000000000000073bdc'
    hex'0000000000000000000000000000000000000000000000000000000000073bdc'
    hex'0000000000000000000000000000000000000000000000000000000000000001'
    hex'00000000000000000000000000000000000000000000000000000000a1e1e224'
    hex'000000000000000000000000000000000000000000000000000001a261c17c80';
  uint64 internal constant ETH_INDEX_PRICE = 146_533;
  uint64 internal constant BTC_INDEX_PRICE = 474_076;

  LighterReadCoreShimHarness internal shim;
  bytes internal ethInput;
  bytes internal btcInput;

  function setUp() public virtual {
    shim = new LighterReadCoreShimHarness();
    ethInput = shim.marketInfoInput(0);
    btcInput = shim.marketInfoInput(1);
  }

  function _installAnswers(bytes memory input, bytes memory answer) internal {
    bytes[] memory inputs = new bytes[](1);
    bytes[] memory answers = new bytes[](1);
    (inputs[0], answers[0]) = (input, answer);
    shim.installAnswers(inputs, answers);
  }

  function _read(
    bytes memory input,
    uint256 gasLimit
  ) internal view returns (bool ok, bytes memory ret, uint256 used) {
    uint256 before = gasleft();
    (ok, ret) = READ_CORE.staticcall{gas: gasLimit}(input);
    used = before - gasleft();
  }
}

/// @notice The forge `READ_CORE` replay (spec: "the forge shim returns the fetched bytes for its
/// input, fails on any other, and costs 20,000 gas within 10%"); gas in LighterReadCoreShimGasTest.
contract LighterReadCoreShimTest is LighterReadCoreShimFixtures {
  function test_inputAndNodeRequestShape() public view {
    assertEq(ethInput, hex'00050000');
    assertEq(btcInput, hex'00050001');
    assertEq(shim.marketInfoInput(2048), hex'00050800');
    assertEq(
      shim.ethCallParams(ethInput),
      '[{"to":"0x6600000000000000000000000000000000000000","data":"0x00050000"},"latest"]'
    );
  }

  function test_replaysTheFetchedBytesForItsInput() public {
    _installAnswers(ethInput, ETH_ANSWER);
    (bool ok, bytes memory ret, ) = _read(ethInput, FORWARDED_GAS);
    assertTrue(ok, 'read');
    assertEq(ret.length, 512, 'live shape');
    assertEq(ret, ETH_ANSWER, 'exactly the fetched bytes');
    assertEq(_indexPrice(ret), ETH_INDEX_PRICE);
  }

  function test_failsWithoutDataOnAnyOtherInput() public {
    _installAnswers(ethInput, ETH_ANSWER);
    _assertFails(btcInput, 'another market id');
    _assertFails(hex'00050800', 'another market id (spot)');
    _assertFails(hex'00040000', 'another selector');
    _assertFails(hex'', 'empty calldata');
    _assertFails(hex'0005000000', 'the input with one more byte');
    _assertFails(hex'000500', 'the input without its last byte');
  }

  function test_twoMarketsInstalledTogetherEachReturnTheirOwnAnswer() public {
    bytes[] memory inputs = new bytes[](2);
    bytes[] memory answers = new bytes[](2);
    (inputs[0], answers[0]) = (ethInput, ETH_ANSWER);
    (inputs[1], answers[1]) = (btcInput, BTC_ANSWER);
    shim.installAnswers(inputs, answers);

    (bool ok, bytes memory ret, ) = _read(ethInput, FORWARDED_GAS);
    assertTrue(ok);
    assertEq(ret, ETH_ANSWER, 'market 0');
    assertEq(_indexPrice(ret), ETH_INDEX_PRICE);
    (ok, ret, ) = _read(btcInput, FORWARDED_GAS);
    assertTrue(ok);
    assertEq(ret, BTC_ANSWER, 'market 1');
    assertEq(_indexPrice(ret), BTC_INDEX_PRICE);
  }

  /// Like the precompile, a read with too little gas forwarded fails.
  function test_failsWhenTooLittleGasIsForwarded() public {
    _installAnswers(ethInput, ETH_ANSWER);
    (bool ok, bytes memory ret, ) = _read(ethInput, 15_000);
    assertFalse(ok);
    assertEq(ret.length, 0);
  }

  function test_installFetchesEachMarketIdFromTheNode() public {
    shim.setNodeAnswer(ethInput, ETH_ANSWER);
    shim.setNodeAnswer(btcInput, BTC_ANSWER);
    shim.install(_ids(0, 1));
    assertEq(shim.fetches(), 2);

    (bool ok, bytes memory ret, ) = _read(ethInput, FORWARDED_GAS);
    assertTrue(ok);
    assertEq(ret, ETH_ANSWER);
    (ok, ret, ) = _read(btcInput, FORWARDED_GAS);
    assertTrue(ok);
    assertEq(ret, BTC_ANSWER);
  }

  function test_secondInstallIsHarmless() public {
    shim.setNodeAnswer(ethInput, ETH_ANSWER);
    shim.install(_ids(0));
    bytes32 codehash = READ_CORE.codehash;

    // READ_CORE has code now: a second install fetches nothing and changes nothing.
    shim.install(_ids(0));
    assertEq(shim.fetches(), 1, 'no second fetch');
    assertEq(READ_CORE.codehash, codehash);
    (bool ok, bytes memory ret, ) = _read(ethInput, FORWARDED_GAS);
    assertTrue(ok);
    assertEq(ret, ETH_ANSWER);

    // Installing the same answers again from bytes leaves the replay as it was.
    _installAnswers(ethInput, ETH_ANSWER);
    assertEq(READ_CORE.codehash, codehash);
    (ok, ret, ) = _read(ethInput, FORWARDED_GAS);
    assertTrue(ok);
    assertEq(ret, ETH_ANSWER);
    _assertFails(btcInput, 'still no other input');
  }

  function test_installsNothingWhenReadCoreHasCode() public {
    vm.etch(READ_CORE, address(new ExistingReadCore()).code);
    bytes32 codehash = READ_CORE.codehash;
    shim.setNodeAnswer(ethInput, ETH_ANSWER);

    shim.install(_ids(0, 1));
    assertEq(shim.fetches(), 0, 'no fetch');
    assertEq(READ_CORE.codehash, codehash, 'code unchanged');
    assertEq(shim.answerAddress(ethInput).code.length, 0, 'no answer recorded');
    (bool ok, bytes memory ret, ) = _read(ethInput, FORWARDED_GAS);
    assertTrue(ok);
    assertEq(ret, abi.encode(true, bytes('existing')), 'the existing READ_CORE answers');
  }

  function test_installRejectsUnpairedAnswers() public {
    bytes[] memory inputs = new bytes[](2);
    bytes[] memory answers = new bytes[](1);
    vm.expectRevert(bytes('READ_CORE replay: one answer per input'));
    shim.installAnswers(inputs, answers);
  }

  /// The replay serves market-info inputs only, and a recorded answer is never empty (the
  /// precompile answers a market-info input with at least 96 bytes; an empty answer means the node
  /// has no READ_CORE).
  function test_installRejectsInputsTheReplayCannotServe() public {
    vm.expectRevert(bytes('READ_CORE replay: not a market-info input'));
    _installAnswers(hex'00040000', ETH_ANSWER);
    vm.expectRevert(bytes('READ_CORE replay: not a market-info input'));
    _installAnswers(hex'0005000000', ETH_ANSWER);
    vm.expectRevert(bytes('READ_CORE replay: not a market-info input'));
    _installAnswers(abi.encode(uint256(0), uint256(0)), ETH_ANSWER);
    vm.expectRevert(bytes('READ_CORE replay: the node returned no answer'));
    _installAnswers(ethInput, hex'');
  }

  /// Regression (review of L4): storage the fork keeps at READ_CORE (a code-hidden Anvil mock's) is
  /// never read as an answer. Under the replay, the 64-byte preimages of the mock's mapping slots
  /// and the mock's own markets that were not recorded all fail like any unrecorded input.
  function test_storageUnderTheReplayIsNeverAnAnswer() public {
    vm.etch(READ_CORE, address(new MockReadCoreStorage()).code);
    MockReadCoreStorage(READ_CORE).setMarket(0, 300_000);
    MockReadCoreStorage(READ_CORE).setMarket(2, 1_000);
    bytes memory markets0 = abi.encode(uint256(0), uint256(0)); // keccak256 = slot of _markets[0]
    bytes memory funding0 = abi.encode(uint256(0), uint256(1)); // keccak256 = slot of _funding[0]
    bytes memory markets2 = abi.encode(uint256(2), uint256(0));
    assertTrue(vm.load(READ_CORE, keccak256(markets0)) != 0, 'the mock left _markets[0]');
    assertTrue(vm.load(READ_CORE, keccak256(funding0)) != 0, 'the mock left _funding[0]');
    assertTrue(vm.load(READ_CORE, keccak256(markets2)) != 0, 'the mock left _markets[2]');

    // eth_getCode(READ_CORE) is 0x: the installer replays market 1 over the mock's storage.
    vm.etch(READ_CORE, hex'');
    shim.setNodeAnswer(btcInput, BTC_ANSWER);
    shim.install(_ids(1));
    assertEq(shim.fetches(), 1);
    assertTrue(vm.load(READ_CORE, keccak256(markets0)) != 0, 'the storage is still there');

    _assertFails(markets0, '64-byte preimage of _markets[0]');
    _assertFails(funding0, '64-byte preimage of _funding[0]');
    _assertFails(markets2, '64-byte preimage of _markets[2]');
    _assertFails(ethInput, 'market 0: in the mock, not recorded');
    _assertFails(hex'00050002', 'market 2: in the mock, not recorded');
    _assertFails(hex'00050003', 'market 3: nowhere');
    (bool ok, bytes memory ret, ) = _read(btcInput, FORWARDED_GAS);
    assertTrue(ok);
    assertEq(ret, BTC_ANSWER, 'the recorded market still answers');
  }

  // ------------------------------------------------------------- deploy script: market ids

  function test_deployScriptReadsTheCoreSourceMarketIds() public {
    DeployLighterDevnetShimHarness deploy = new DeployLighterDevnetShimHarness();
    deploy.setManifestJson(
      '{"oracle":{"coreSources":[{"marketId":0},{"marketId":1},{"marketId":2048}]}}'
    );
    uint16[] memory ids = deploy.exposed_coreSourceMarketIds();
    assertEq(ids.length, 3);
    assertEq(ids[0], 0);
    assertEq(ids[1], 1);
    assertEq(ids[2], 2048);

    deploy.setManifestJson('{"oracle":{"coreSources":[]}}');
    assertEq(deploy.exposed_coreSourceMarketIds().length, 0);

    deploy.setManifestJson('{"oracle":{"coreSources":[{"marketId":65536}]}}');
    vm.expectRevert(bytes('manifest: oracle.coreSources marketId does not fit uint16'));
    deploy.exposed_coreSourceMarketIds();
  }

  // ------------------------------------------------------------------------------ helpers

  /// A failed read returns no data and burns all the gas it was given (`invalid()`).
  function _assertFails(bytes memory input, string memory label) internal view {
    (bool ok, bytes memory ret, uint256 used) = _read(input, FORWARDED_GAS);
    assertFalse(ok, label);
    assertEq(ret.length, 0, label);
    assertGe(used, FORWARDED_GAS, label);
  }

  function _indexPrice(bytes memory answer) internal pure returns (uint64) {
    (bool found, bytes memory data) = abi.decode(answer, (bool, bytes));
    require(found && data.length == 416, 'not a market-info answer');
    return abi.decode(data, (ReadCoreMarketInfo)).indexPrice;
  }

  function _ids(uint16 a) internal pure returns (uint16[] memory ids) {
    ids = new uint16[](1);
    ids[0] = a;
  }

  function _ids(uint16 a, uint16 b) internal pure returns (uint16[] memory ids) {
    ids = new uint16[](2);
    (ids[0], ids[1]) = (a, b);
  }
}

/// @notice A read costs its caller the precompile's 20,000 gas within 10%. The replay is installed
/// in setUp, a transaction of its own: the test's first read is READ_CORE's first touch in its
/// transaction (cold, EIP-2929), the second is warm. (`vm.cool` does not make an account cold again
/// once it was loaded in the transaction.)
contract LighterReadCoreShimGasTest is LighterReadCoreShimFixtures {
  function setUp() public override {
    super.setUp();
    _installAnswers(ethInput, ETH_ANSWER);
  }

  function test_readCostsAbout20kGasFromTheCaller() public view {
    (bool ok, bytes memory ret, uint256 cold) = _read(ethInput, FORWARDED_GAS);
    assertTrue(ok);
    assertEq(ret, ETH_ANSWER);
    (bool ok2, , uint256 warm) = _read(ethInput, FORWARDED_GAS);
    assertTrue(ok2);
    console.log('gas from the caller, READ_CORE cold:', cold);
    console.log('gas from the caller, READ_CORE warm:', warm);
    assertGt(cold, warm + 2_000, 'the first read pays the cold account access');
    assertGe(cold, 18_000, 'cold read below 18,000 gas');
    assertLe(cold, 22_000, 'cold read above 22,000 gas');
    assertGe(warm, 18_000, 'warm read below 18,000 gas');
    assertLe(warm, 22_000, 'warm read above 22,000 gas');
  }
}

// ------------------------------------------------------------------ phases of the deploy script

/// @dev Reads its price like lumina-oracle's LighterCorePriceSource: market 0 through READ_CORE,
/// 25,000 gas forwarded, and a revert on anything but a priced perp answer.
contract ReadCoreEthSource {
  address internal constant READ_CORE = 0x6600000000000000000000000000000000000000;
  uint16 public constant MARKET_ID = 0;
  uint8 public constant PRICE_DECIMALS = 2;
  uint256 public constant MIN_PRICE = 100e8;
  uint256 public constant MAX_PRICE = 100_000e8;

  function latestAnswer() external view returns (int256) {
    (bool ok, bytes memory ret) = READ_CORE.staticcall{gas: 25_000}(
      abi.encodePacked(uint16(0x0005), MARKET_ID)
    );
    require(ok, 'ETH source: the READ_CORE read failed');
    require(ret.length >= 96, 'ETH source: READ_CORE returned no market info');
    (bool found, bytes memory data) = abi.decode(ret, (bool, bytes));
    require(found && data.length == 416, 'ETH source: market not found');
    ReadCoreMarketInfo memory info = abi.decode(data, (ReadCoreMarketInfo));
    uint256 price = uint256(info.indexPrice) * 10 ** (8 - PRICE_DECIMALS);
    require(info.marketType == 0 && price >= MIN_PRICE && price <= MAX_PRICE, 'ETH source: price');
    return int256(price);
  }
}

contract FixedUsdSource {
  uint256 public constant PRICE = 1e8;

  function latestAnswer() external pure returns (int256) {
    return int256(PRICE);
  }
}

/// @dev Runs real phases. The node is a table of recorded READ_CORE answers; a fetch it has no
/// answer for reverts. The deployer nonce check (eth_getTransactionCount) and the FOUNDRY_LIBRARIES
/// link check need a node and linked libraries; neither is under test here.
contract DeployLighterDevnetPhaseHarness is DeployLighterDevnet {
  mapping(bytes32 => bytes) internal _node;
  uint256 public fetches;

  function setNodeAnswer(bytes memory input, bytes memory answer) external {
    _node[keccak256(input)] = answer;
  }

  function _fetchReadCoreAnswer(
    bytes memory input
  ) internal override returns (bytes memory answer) {
    answer = _node[keccak256(input)];
    require(answer.length > 0, 'harness: a fetch without a node answer');
    fetches++;
  }

  function _requireNoForgeLibraryDeploys(address) internal override {}

  function _requireLibrariesLinked() internal view override {}
}

/// @notice The replay is installed by `_begin()`, before `_checkSources()` reads the ETH price, on
/// a market deployed locally with READ_CORE empty (as on a fork of the devnet); clearListingRoles()
/// installs nothing and fetches nothing.
contract DeployLighterDevnetReadCoreTest is LighterReadCoreShimFixtures, LighterMarketInput {
  address internal constant SAFE_SINGLETON_FACTORY = 0x914d7Fec6aaC8cd542e72Bca78B30650d45643d7;
  string internal constant MANIFEST = 'reports/lighter/test-read-core-replay.json';

  address internal deployer = makeAddr('deployer');
  address internal keeper = makeAddr('keeper');
  address internal safe;
  address internal multicall3;
  address internal ethSource;
  address internal usdcSource;
  address internal listingPayload;
  address internal setupBatch;
  MarketReport internal report;

  function setUp() public override {
    super.setUp();
    vm.chainId(LIGHTER_DEVNET_CHAIN_ID);
    vm.etch(
      SAFE_SINGLETON_FACTORY,
      hex'7fffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffe03601600081602082378035828234f58015156039578182fd5b8082525050506014600cf3'
    );
    WETH9 weth = new WETH9();
    vm.etch(LIGHTER_WETH9, address(weth).code);
    for (uint256 slot = 0; slot < 3; slot++) {
      vm.store(LIGHTER_WETH9, bytes32(slot), vm.load(address(weth), bytes32(slot)));
    }
    vm.etch(LIGHTER_USDC, address(new LighterTestUsdc()).code);
    safe = address(new CodeHolder());
    multicall3 = address(new CodeHolder());
    listingPayload = address(new CodeHolder());
    ethSource = address(new ReadCoreEthSource());
    usdcSource = address(new FixedUsdSource());

    (
      Roles memory roles,
      MarketConfig memory config,
      DeployFlags memory flags,
      MarketReport memory empty
    ) = _getLighterMarketInput(
        deployer,
        LighterExternalAddresses({
          safe: safe,
          ethPriceSource: ethSource,
          usdcPriceSource: usdcSource
        })
      );
    setupBatch = vm.computeCreateAddress(deployer, vm.getNonce(deployer));
    vm.startPrank(deployer);
    report = AaveV3BatchOrchestration.deployAaveV3(deployer, roles, config, flags, empty);
    address[] memory assets = new address[](2);
    address[] memory sources = new address[](2);
    (assets[0], sources[0]) = (LIGHTER_WETH9, ethSource);
    (assets[1], sources[1]) = (LIGHTER_USDC, usdcSource);
    AaveOracle(report.aaveOracle).setAssetSources(assets, sources);
    vm.stopPrank();
    assertEq(READ_CORE.code.length, 0, 'READ_CORE starts empty, as on a fork of the devnet');
  }

  /// One test: LUMINA_MANIFEST is process-wide and forge runs tests in parallel.
  function test_phasesInstallTheReplayInBegin_clearListingRolesDoesNot() public {
    vm.createDir('reports/lighter', true);
    vm.writeFile(MANIFEST, _manifestJson());
    vm.setEnv('LUMINA_MANIFEST', MANIFEST);
    DeployLighterDevnetPhaseHarness phase = new DeployLighterDevnetPhaseHarness();

    // clearListingRoles reads no price: it fetches nothing (a fetch would revert) and installs nothing.
    phase.clearListingRoles();
    assertEq(phase.fetches(), 0, 'clearListingRoles fetched');
    assertEq(READ_CORE.code.length, 0, 'clearListingRoles installed the replay');

    // deployMarket installs the replay before its checks read the ETH price: the phase completes.
    phase.setNodeAnswer(ethInput, ETH_ANSWER);
    phase.deployMarket();
    assertEq(phase.fetches(), 1, 'one fetch, market 0');
    assertGt(READ_CORE.code.length, 0, 'deployMarket installed the replay');
    assertEq(ReadCoreEthSource(ethSource).latestAnswer(), int256(uint256(ETH_INDEX_PRICE)) * 1e6);
    vm.removeFile(MANIFEST);
  }

  function _manifestJson() internal view returns (string memory) {
    string memory inputs = string.concat(
      '{"schemaVersion":1,"environment":"lighter-devnet","chainId":19529,"deployer":"',
      vm.toString(deployer),
      '","safe":{"address":"',
      vm.toString(safe),
      '"},"bots":{"keeper":"',
      vm.toString(keeper),
      '"},"multicall3":"',
      vm.toString(multicall3),
      '","assets":{"WETH":{"address":"',
      vm.toString(LIGHTER_WETH9),
      '"},"USDC":{"address":"',
      vm.toString(LIGHTER_USDC),
      '"}}'
    );
    string memory oracle = string.concat(
      ',"oracle":{"coreSources":[{"address":"',
      vm.toString(ethSource),
      '","asset":"',
      vm.toString(LIGHTER_WETH9),
      '","marketId":0,"priceDecimals":2,"minPrice8":10000000000,"maxPrice8":10000000000000}]',
      ',"fixedSources":[{"address":"',
      vm.toString(usdcSource),
      '","asset":"',
      vm.toString(LIGHTER_USDC),
      '"}]},"markets":{"core":[{"asset":"',
      vm.toString(LIGHTER_WETH9),
      '","seedAmount":"10000000000000000"},{"asset":"',
      vm.toString(LIGHTER_USDC),
      '","seedAmount":"25000000"}]}'
    );
    return string.concat(inputs, oracle, _contractsJson(), '}');
  }

  function _contractsJson() internal view returns (string memory) {
    string memory a = string.concat(
      ',"contracts":{',
      _entry('ethPriceSource', ethSource),
      _entry('usdcPriceSource', usdcSource),
      _entry('poolAddressesProvider', report.poolAddressesProvider),
      _entry('poolAddressesProviderRegistry', report.poolAddressesProviderRegistry),
      _entry('aclManager', report.aclManager),
      _entry('pool', report.poolProxy),
      _entry('poolConfigurator', report.poolConfiguratorProxy)
    );
    string memory b = string.concat(
      _entry('aaveOracle', report.aaveOracle),
      _entry('poolDataProvider', report.protocolDataProvider),
      _entry('reserveInterestRateStrategy', report.defaultInterestRateStrategy),
      _entry('configEngine', report.configEngine),
      _entry('emissionManager', report.emissionManager),
      _entry('proxyAdmin', report.proxyAdmin),
      _entry('wrappedTokenGateway', report.wrappedTokenGateway),
      _entry('marketSetupBatch', setupBatch)
    );
    return string.concat(a, b, '"listingPayload":{"address":"', vm.toString(listingPayload), '"}}');
  }

  function _entry(string memory name, address a) internal pure returns (string memory) {
    return string.concat('"', name, '":{"address":"', vm.toString(a), '"},');
  }
}
