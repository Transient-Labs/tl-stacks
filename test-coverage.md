# Test Coverage

Generated with `make test-cov` for 2.8.0 (`forge coverage --no-match-coverage "(script|test|Foo|Bar)" --no-match-test test_deploymentCodeSize`). Coverage builds without the optimizer, so the EIP-170 code size tests are skipped here; they run in `forge test`.

| File                            | % Lines           | % Statements       | % Branches        | % Funcs           |
|---------------------------------|-------------------|--------------------|-------------------|-------------------|
| src/TLAuctionHouse.sol          | 100.00% (324/324) | 100.00% (426/426)  | 100.00% (130/130) | 100.00% (46/46)   |
| src/TLStacks1155.sol            | 99.63% (270/271)  | 99.73% (374/375)   | 98.94% (93/94)    | 100.00% (36/36)   |
| src/TLStacks721.sol             | 99.66% (297/298)  | 99.76% (408/409)   | 99.00% (99/100)   | 100.00% (41/41)   |
| src/helpers/CreatorLookup.sol   | 100.00% (6/6)     | 100.00% (5/5)      | 100.00% (3/3)     | 100.00% (1/1)     |
| src/helpers/RoyaltyLookup.sol   | 100.00% (11/11)   | 100.00% (11/11)    | 100.00% (2/2)     | 100.00% (3/3)     |
| src/lib/CurrencyAllowlist.sol   | 100.00% (5/5)     | 100.00% (5/5)      | N/A (0/0)         | 100.00% (2/2)     |
| src/lib/SanctionsCompliance.sol | 100.00% (9/9)     | 100.00% (8/8)      | 100.00% (1/1)     | 100.00% (3/3)     |
| src/lib/TransferHelper.sol      | 100.00% (19/19)   | 100.00% (26/26)    | 100.00% (6/6)     | 100.00% (5/5)     |
| Total                           | 99.79% (941/943)  | 99.84% (1263/1265) | 99.40% (334/336)  | 100.00% (137/137) |

The uncovered line and branch in each stacks contract is the schedule check in `_storeDrop` (`TLStacks721.sol:705-708`, `TLStacks1155.sol:699-702`). It guards the `uint64` casts but can't be reached, because `_validateDropDuration` already rejects the same inputs.
