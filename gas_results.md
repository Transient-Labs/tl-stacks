# Gas Results

Generated with `forge test --gas-report` for 2.8.0 (Solidity 0.8.30, optimizer 4200 runs, EVM `osaka`).

The Max column includes adversarial tests, such as royalty lookups that burn all forwarded gas and very large batch mints, so use the Median for typical costs.

| src/TLAuctionHouse.sol:TLAuctionHouse Contract |                 |        |        |            |         |
|------------------------------------------------|-----------------|--------|--------|------------|---------|
| Deployment Cost                                | Deployment Size |        |        |            |         |
|                                        4830353 |           22254 |        |        |            |         |
|                                                |                 |        |        |            |         |
| Function Name                                  | Min             | Avg    | Median | Max        | # Calls |
| BASIS                                          |             252 |    252 |    252 |        252 |   10754 |
| EXTENSION_TIME                                 |             296 |    296 |    296 |        296 |    5614 |
| MAX_AUCTION_DURATION                           |             273 |    273 |    273 |        273 |    3127 |
| MAX_PROTOCOL_FEE_BPS                           |             251 |    251 |    251 |        251 |    1865 |
| MAX_ROYALTY_BPS                                |             251 |    251 |    251 |        251 |     506 |
| MAX_ROYALTY_RECIPIENTS                         |             274 |    274 |    274 |        274 |    8758 |
| SELLER_SETTLEMENT_GRACE_PERIOD                 |             316 |    316 |    316 |        316 |     119 |
| SETTLEMENT_GRACE_PERIOD                        |             293 |    293 |    293 |        293 |     410 |
| acceptOwnership                                |           30286 |  30297 |  30286 |      33086 |     254 |
| allowedCurrencies                              |            2591 |   2591 |   2591 |       2591 |       1 |
| batchList                                      |           30711 | 110960 |  60461 |     349857 |    1203 |
| bid                                            |           29764 |  75385 |  74638 |     350215 |   65279 |
| buyNow                                         |           30228 | 110314 |  47821 |    1008733 |   15327 |
| cancelUnsettledAuction                         |           41223 |  59635 |  41270 |     114409 |    2010 |
| claimFunds                                     |           32191 |  42612 |  40548 |      81195 |    1830 |
| claimNft                                       |           32611 |  48004 |  40955 |     100779 |    1751 |
| claimableFunds                                 |             737 |   2736 |   2737 |       2737 |   27316 |
| claimableNft                                   |            2732 |   2732 |   2732 |       2732 |   12631 |
| creatorLookup                                  |            2469 |   2469 |   2469 |       2469 |     254 |
| delist                                         |           41115 |  85269 | 101329 |     123949 |    2338 |
| getIfPrimarySale                               |           13972 |  13972 |  13972 |      13972 |    6075 |
| getListing                                     |            3475 |  15474 |  15475 |      15475 |  230601 |
| getNextBid                                     |            2626 |  15231 |  15274 |      15274 |   26785 |
| getRoyalty                                     |            3142 |  27017 |  22614 |   47078042 |    8110 |
| list                                           |           30286 | 186169 | 185621 |     240516 |   19438 |
| minRoyaltyLookupGas                            |            2395 |   2395 |   2395 |       2395 |       3 |
| oracle                                         |            2425 |   2425 |   2425 |       2425 |     253 |
| owner                                          |            2419 |   2419 |   2419 |       2419 |     256 |
| pause                                          |           23762 |  33107 |  30021 |      47150 |    2593 |
| paused                                         |            2377 |   2377 |   2377 |       2377 |       1 |
| payoutGasLimit                                 |            2395 |   2395 |   2395 |       2395 |    1013 |
| pendingOwner                                   |            2441 |   2441 |   2441 |       2441 |     508 |
| protocolFeeBps                                 |            2352 |   2352 |   2352 |       2352 |   13360 |
| protocolFeeReceiver                            |            2460 |   2460 |   2460 |       2460 |    2730 |
| removeProtocolFee                              |           24375 |  29926 |  30859 |      33659 |    2144 |
| renounceOwnership                              |            2432 |   2441 |   2441 |       2451 |       2 |
| retryPayout                                    |           32155 |  82930 |  50495 |     320435 |       8 |
| royaltyLookup                                  |            2404 |   2404 |   2404 |       2404 |     254 |
| setCreatorLookup                               |           23772 |  32420 |  30310 |      47650 |     687 |
| setCurrencyAllowed                             |           24249 |  41834 |  47786 |      47990 |    3597 |
| setMinRoyaltyLookupGas                         |           23708 |  28432 |  29995 |      30031 |       4 |
| setPayoutGasLimit                              |           23720 |  26946 |  27262 |      30434 |    1018 |
| setProtocolFeeSettings                         |           23987 |  42805 |  40865 |      77853 |    3064 |
| setRoyaltyLookup                               |           23815 |  30624 |  30353 |      47693 |    6609 |
| setSanctionsOracle                             |           23794 |  36148 |  47701 |      47701 |     531 |
| settleAuction                                  |           29290 | 379180 | 184384 | 1022352647 |    9939 |
| topUpBid                                       |           29510 |  50260 |  51694 |      90273 |    4085 |
| transferOwnership                              |           23793 |  35880 |  30714 |      47814 |     509 |
| updateListing                                  |           30313 |  68833 |  73323 |      91319 |    1036 |
| updatePayoutReceiver                           |           29497 |  56932 |  59637 |      81537 |    1543 |

| src/TLStacks1155.sol:TLStacks1155 Contract |                 |        |        |        |         |
|--------------------------------------------|-----------------|--------|--------|--------|---------|
| Deployment Cost                            | Deployment Size |        |        |        |         |
|                                    4073186 |           19333 |        |        |        |         |
|                                            |                 |        |        |        |         |
| Function Name                              | Min             | Avg    | Median | Max    | # Calls |
| MAX_SELLER_FEE_BPS                         |             252 |    252 |    252 |    252 |    1265 |
| acceptOwnership                            |           30282 |  30293 |  30282 |  33082 |     254 |
| allowedCurrencies                          |            2612 |   2612 |   2612 |   2612 |       1 |
| closeDrop                                  |           37923 |  69070 |  72203 |  89003 |    1752 |
| configureDrop                              |           31120 | 145106 | 158064 | 201528 |   10767 |
| erc20SellerFeeBps                          |            2372 |   2372 |   2372 |   2372 |     892 |
| ethSellerFeeBps                            |            2373 |   2373 |   2373 |   2373 |    2012 |
| getDrop                                    |            3012 |  17009 |  17012 |  17012 |   25958 |
| getDropPhase                               |            2926 |  16517 |  16360 |  16927 |   13741 |
| getDropRound                               |             701 |   2700 |   2701 |   2701 |   12256 |
| getDrops                                   |           34625 |  34625 |  34625 |  34625 |       1 |
| getNumberMinted                            |            1454 |   7448 |   7454 |   7454 |    4597 |
| isSellerFeeWaived                          |            2995 |   4992 |   4995 |   4995 |    1900 |
| oracle                                     |            2427 |   2427 |   2427 |   2427 |     253 |
| owner                                      |            2441 |   2441 |   2441 |   2441 |     256 |
| pause                                      |           23739 |  31315 |  25917 |  47115 |    2829 |
| paused                                     |            2393 |   2393 |   2393 |   2393 |       1 |
| pendingOwner                               |            2419 |   2419 |   2419 |   2419 |     508 |
| protocolFee                                |            2372 |   2372 |   2372 |   2372 |    2652 |
| protocolFeeReceiver                        |            2405 |   2405 |   2405 |   2405 |    1016 |
| purchase                                   |           32054 | 120690 | 138782 | 207969 |   14489 |
| renounceOwnership                          |            2409 |   2418 |   2418 |   2428 |       2 |
| setCurrencyAllowed                         |           24283 |  47871 |  48012 |  48012 |     568 |
| setProtocolFeeSettings                     |           24280 |  44190 |  46107 |  80175 |    5147 |
| setSanctionsOracle                         |           47698 |  47698 |  47698 |  47698 |       3 |
| transferOwnership                          |           23792 |  35878 |  30710 |  47810 |     509 |
| updateDropAllowance                        |           29387 |  52663 |  52994 |  82103 |    3079 |
| updateDropDecayRate                        |           29377 |  51266 |  53576 |  82528 |    3578 |
| updateDropDuration                         |           29708 |  53539 |  53387 |  88685 |    4033 |
| updateDropPayoutReceiver                   |           29730 |  52976 |  53325 |  71012 |    3380 |
| updateDropPresaleMerkleRoot                |           29363 |  53392 |  53342 |  82166 |    3351 |
| updateDropPrices                           |           29785 |  59220 |  54056 | 105134 |    3638 |
| updateDropSupply                           |           29365 |  51320 |  52972 |  67769 |    2813 |
| waiveSellerFee                             |           24342 |  40472 |  50829 |  50841 |    2255 |
| withdrawFunds                              |           23931 |  31635 |  31005 |  40017 |     759 |

| src/TLStacks721.sol:TLStacks721 Contract |                 |        |        |          |         |
|------------------------------------------|-----------------|--------|--------|----------|---------|
| Deployment Cost                          | Deployment Size |        |        |          |         |
|                                  4524218 |           21429 |        |        |          |         |
|                                          |                 |        |        |          |         |
| Function Name                            | Min             | Avg    | Median | Max      | # Calls |
| MAX_SELLER_FEE_BPS                       |             307 |    307 |    307 |      307 |    1265 |
| acceptOwnership                          |           30282 |  30293 |  30282 |    33082 |     254 |
| allowedCurrencies                        |            2612 |   2612 |   2612 |     2612 |       1 |
| closeDrop                                |           37752 |  73896 |  76450 |   103759 |    1999 |
| configureDrop                            |           31832 | 167954 | 176467 |   287819 |   10927 |
| erc20SellerFeeBps                        |            2383 |   2383 |   2383 |     2383 |    1185 |
| ethSellerFeeBps                          |            2361 |   2361 |   2361 |     2361 |    3258 |
| getDrop                                  |            3975 |  19950 |  19975 |    26354 |   29962 |
| getDropPhase                             |            3681 |  19167 |  18942 |    19682 |   17417 |
| getDropRound                             |             618 |   2617 |   2618 |     2618 |   13760 |
| getMintedIndices                         |            5319 |   9982 |  10108 |    14858 |     267 |
| getNumberMinted                          |            1276 |   7272 |   7276 |     7276 |    7459 |
| isIndexMinted                            |            1000 |   4998 |   5000 |     5000 |    5537 |
| isSellerFeeWaived                        |            2856 |   4854 |   4856 |     4856 |    3440 |
| oracle                                   |            2427 |   2427 |   2427 |     2427 |     253 |
| owner                                    |            2397 |   2397 |   2397 |     2397 |     256 |
| pause                                    |           23762 |  31460 |  25940 |    47138 |    2709 |
| paused                                   |            2393 |   2393 |   2393 |     2393 |       1 |
| pendingOwner                             |            2419 |   2419 |   2419 |     2419 |     508 |
| protocolFee                              |            2384 |   2384 |   2384 |     2384 |    4193 |
| protocolFeeReceiver                      |            2426 |   2426 |   2426 |     2426 |     763 |
| purchase                                 |           31878 | 299101 | 213310 | 11616303 |   14438 |
| purchaseSelected                         |           32375 | 169946 |  59314 |  3841134 |    3394 |
| renounceOwnership                        |            2409 |   2418 |   2418 |     2428 |       2 |
| setCurrencyAllowed                       |           24239 |  47830 |  47968 |    47968 |     579 |
| setProtocolFeeSettings                   |           24279 |  43545 |  46106 |    80174 |    4701 |
| setSanctionsOracle                       |           47719 |  47719 |  47719 |    47719 |       3 |
| transferOwnership                        |           23770 |  35855 |  30688 |    47788 |     509 |
| updateDropAllowance                      |           29206 |  55840 |  55415 |    85429 |    3019 |
| updateDropDecayRate                      |           29250 |  53190 |  56236 |    91441 |    3532 |
| updateDropDuration                       |           29529 |  56688 |  55822 |    97510 |    3589 |
| updateDropPayoutReceiver                 |           29570 |  55795 |  56328 |    74393 |    3201 |
| updateDropPresaleMerkleRoot              |           29206 |  56080 |  56204 |    85516 |    3190 |
| updateDropPrices                         |           29637 |  58741 |  56695 |    91585 |    3244 |
| updateDropSupply                         |           29229 |  52976 |  55438 |    71226 |    2738 |
| waiveSellerFee                           |           24203 |  38777 |  30278 |    50178 |    2287 |
| withdrawFunds                            |           23953 |  31658 |  31027 |    40039 |     759 |


Ran 17 test suites in 76.37s (200.86s CPU time): 375 tests passed, 0 failed, 0 skipped (375 total tests)
