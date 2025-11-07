## Summary

This PR introduces a complete system for tokenizing and trading verified pump efficiency improvements. The implementation includes two smart contracts that work together to create a transparent marketplace for energy savings certificates.

## Changes

### Contracts Added

#### `baseline-attestation.clar` (196 lines)
Establishes immutable records of pump performance before efficiency upgrades.

**Key Features:**
- **Attestation Creation**: Operators register pumps with baseline kWh/m³ metrics
- **Data Storage**: Stores pump ID, flow rate, location, model, and timestamp
- **Verification System**: Authorized verifiers can lock attestations after validation
- **Operator Tracking**: Maps operators to their registered pumps (up to 100 per operator)
- **Reverse Lookup**: Attestation ID to pump ID mapping for efficient queries

**Public Functions:**
- `create-attestation`: Register new baseline measurement
- `verify-attestation`: Lock attestation after verification
- `add-verifier` / `remove-verifier`: Manage authorized verifiers

**Read-Only Functions:**
- `get-attestation`: Retrieve attestation by pump ID
- `get-attestation-by-id`: Retrieve by attestation ID
- `get-operator-pumps`: List all pumps for an operator
- `calculate-annual-baseline-consumption`: Estimate annual energy usage

#### `certificate-issuance.clar` (310 lines)
Mints tradable certificates representing verified energy savings.

**Key Features:**
- **Certificate Minting**: Creates certificates from verified savings calculations
- **Double-Mint Prevention**: Each pump can only generate one certificate
- **Transfer System**: Full ownership transfer with history tracking
- **Balance Management**: Tracks certificate ownership per principal
- **Revocation**: Contract owner can revoke fraudulent certificates
- **Savings Calculation**: Automated computation of annual kWh savings

**Public Functions:**
- `mint-certificate`: Create new certificate from verified savings
- `transfer-certificate`: Transfer ownership to another principal
- `revoke-certificate`: Invalidate certificate with reason
- `add-minter` / `remove-minter`: Manage authorized minters

**Read-Only Functions:**
- `get-certificate`: Retrieve certificate details
- `get-certificate-by-pump`: Look up by pump ID
- `get-balance`: Check owner's certificate count
- `calculate-savings-percentage`: Compute efficiency improvement
- `get-transfer-history`: View complete transfer chain
- `get-total-kwh-saved`: Global impact metrics

## Technical Implementation

### Data Structures

**Baseline Attestation:**
```clarity
{
  operator: principal,
  baseline-kwh-per-cubic-meter: uint,
  flow-rate-cubic-meters-per-hour: uint,
  timestamp: uint,
  location: string-ascii,
  pump-model: string-ascii,
  attestation-id: uint,
  is-locked: bool,
  verifier: optional principal
}
```

**Certificate:**
```clarity
{
  pump-id: string-ascii,
  owner: principal,
  kwh-savings-annual: uint,
  baseline-kwh: uint,
  post-upgrade-kwh: uint,
  flow-rate: uint,
  mint-timestamp: uint,
  is-revoked: bool,
  revocation-reason: optional string-ascii
}
```

### Security Measures

1. **Authorization Controls**: Only authorized verifiers and minters can perform sensitive operations
2. **Validation Checks**: Comprehensive input validation on all metrics
3. **Double-Minting Prevention**: Pump IDs tracked to prevent duplicate certificates
4. **Lock Mechanism**: Attestations can be locked after verification
5. **Revocation System**: Fraudulent certificates can be invalidated
6. **Transfer Restrictions**: Prevent self-transfers and transfers of revoked certificates

### Validation Rules

- Metrics must be > 0 and ≤ 1,000,000
- Pump IDs must be non-empty strings
- Savings must be positive (post-upgrade < baseline)
- Only owners can transfer certificates
- Only contract owner can manage authorized users

## Workflow

1. **Baseline Recording**
   - Operator calls `create-attestation` with pre-upgrade metrics
   - System stores immutable baseline record
   - Verifier reviews and locks attestation

2. **Certificate Minting**
   - After upgrade, authorized minter submits post-upgrade metrics
   - System calculates annual savings: `(baseline - post) × flow-rate × hours`
   - Certificate minted to operator's address

3. **Trading**
   - Certificate owners transfer to buyers via `transfer-certificate`
   - Full transfer history maintained on-chain
   - Balances updated automatically

## Testing

All contracts validated with `clarinet check`:
- ✔ 2 contracts checked
- 12 warnings (unchecked data - expected for user inputs)
- 0 errors

## Impact

This system creates economic incentives for pump efficiency upgrades by:
- Converting energy savings into tradable assets
- Providing transparent verification of improvements
- Enabling secondary markets for efficiency certificates
- Supporting ESG reporting and compliance

**Potential Use Cases:**
- Industrial water pumping facilities
- Agricultural irrigation systems
- Municipal water utilities
- Corporate sustainability programs
