# AssessorX

AssessorX empowers citizens to challenge property valuations and shape local tax policy through decentralized petitions on the Stacks blockchain. By combining on-chain property records, formal valuation challenges, community-driven petitions, and stake-weighted governance, AssessorX brings transparency and civic participation to property assessment processes that have historically been opaque and difficult to contest.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Architecture](#architecture)
  - [Roles](#roles)
  - [Data Structures](#data-structures)
  - [Status Codes](#status-codes)
  - [Governance Parameters](#governance-parameters)
- [Contract Functions](#contract-functions)
  - [Governance Administration](#governance-administration)
  - [Citizen Registration and Staking](#citizen-registration-and-staking)
  - [Property Management](#property-management)
  - [Valuation Challenges](#valuation-challenges)
  - [Tax Policy Petitions](#tax-policy-petitions)
  - [Read-Only Functions](#read-only-functions)
- [Error Reference](#error-reference)
- [Installation](#installation)
- [Running Tests](#running-tests)
- [Deployment](#deployment)
- [Security Considerations](#security-considerations)
- [License](#license)

---

## Overview

AssessorX is a Clarity smart contract deployed on the Stacks blockchain. It provides a structured, auditable process through which:

1. Authorized assessors register properties with official valuations.
2. Registered citizens stake STX to participate in governance.
3. Citizens file formal challenges against property valuations they believe are inaccurate, backed by off-chain evidence.
4. The community votes on challenges using stake-weighted voting.
5. Citizens create and vote on petitions requesting changes to local tax policy.
6. Outcomes are finalized on-chain and reputation scores track participant behavior over time.

---

## Features

- **Property Registry** — Assessors register properties with parcel IDs and valuations. A parcel index enables fast lookup by external parcel reference.
- **Citizen Staking** — Citizens register by staking a minimum amount of STX, which determines their vote weight. Additional stake can be added or partially withdrawn at any time.
- **Valuation Challenges** — Any registered citizen (except the property's assessor) may file a challenge against a property's assessed value, providing a proposed alternative valuation, a SHA-256 evidence hash pointing to off-chain documentation, and a written rationale.
- **Stake-Weighted Voting** — Votes on challenges and petitions are weighted by the voter's stake. One base vote is awarded plus one additional vote per full minimum-stake increment, capped at a total weight of 10.
- **Challenge Finalization** — After the voting period closes, anyone may call the finalization function. If quorum is met and the approval threshold is reached, the challenge is accepted and the property's valuation is updated on-chain automatically.
- **Tax Policy Petitions** — Citizens can create formal petitions requesting a specific basis-point reduction in local tax rates, backed by a policy document hash, stake, and a community vote.
- **Petition Endorsements** — Any address may sign a petition without staking, providing a lightweight endorsement count separate from weighted votes.
- **Reputation System** — Each citizen carries a reputation score from 0 to 100 (starting at 50). Successful challenges and passed petitions improve reputation; withdrawals, failed challenges, and canceled petitions reduce it.
- **Configurable Governance** — The contract owner can adjust the voting period, minimum stake, quorum threshold, and approval threshold at any time.
- **Assessor Whitelist** — Only addresses explicitly added to the assessor whitelist by the contract owner may register or update properties.

---

## Architecture

### Roles

| Role | Description |
|---|---|
| Contract Owner | The principal that deployed the contract. Manages the assessor whitelist and all governance parameters. |
| Assessor | A whitelisted principal authorized to register new properties and update their valuations when no active challenge exists. |
| Citizen | Any principal that has registered and staked the minimum required STX. Citizens may file challenges, create petitions, vote, and sign petitions. |
| Voter / Signer | Any registered citizen may vote on challenges and petitions. Any address (including non-citizens) may sign a petition as an endorsement. |

### Data Structures

**citizens** — Tracks each registered principal's registration block height, staked amount, activity counters, and reputation score.

**properties** — Stores each property's owner, assessor, external parcel ID, assessed valuation, block height of last update, challenge count, and a reference to any currently active challenge.

**parcel-index** — Maps external parcel ID strings to internal property IDs for efficient lookups.

**challenges** — Records the full lifecycle of a valuation challenge: property reference, challenger, original and proposed valuations, evidence hash, rationale, stake, status, voting windows, vote tallies, and finalization block.

**petitions** — Records the full lifecycle of a tax policy petition: creator, title, description, policy hash, target reduction in basis points, stake, status, voting windows, vote tallies, endorsement count, and finalization block.

**challenge-votes** — Stores each voter's position, weight, and timestamp for a given challenge. Prevents double-voting.

**petition-votes** — Stores each voter's position, weight, and timestamp for a given petition. Prevents double-voting.

**petition-signatures** — Stores lightweight endorsement records for petition signers.

**assessors** — Tracks the active status and registration block of each whitelisted assessor.

### Status Codes

**Challenge Status**

| Constant | Value | Meaning |
|---|---|---|
| STATUS-PENDING | 0 | Reserved (not currently assigned) |
| STATUS-ACTIVE | 1 | Challenge is open for voting |
| STATUS-ACCEPTED | 2 | Challenge passed; valuation updated |
| STATUS-REJECTED | 3 | Challenge failed to meet quorum or approval threshold |
| STATUS-WITHDRAWN | 4 | Challenger withdrew before voting ended |

**Petition Status**

| Constant | Value | Meaning |
|---|---|---|
| PETITION-ACTIVE | 0 | Petition is open for voting and signatures |
| PETITION-PASSED | 1 | Petition met quorum and approval threshold |
| PETITION-FAILED | 2 | Petition did not meet quorum or approval threshold |
| PETITION-CANCELED | 3 | Creator canceled the petition before voting ended |

### Governance Parameters

| Parameter | Default | Description |
|---|---|---|
| voting-period | 1440 blocks (~10 days) | Number of Stacks blocks a challenge or petition remains open for voting |
| min-stake | 1,000,000 micro-STX (1 STX) | Minimum STX stake required to register, file a challenge, or create a petition |
| quorum-threshold | 10% | Percentage of total registered citizens whose combined vote weight must be reached for a result to be valid |
| approval-threshold | 51% | Percentage of total vote weight that must be in favor for a challenge or petition to pass |

---

## Contract Functions

### Governance Administration

---

#### `add-assessor`

```
(add-assessor (addr principal)) -> (response bool uint)
```

Adds a principal to the assessor whitelist, granting them permission to register and update properties.

**Parameters**

| Name | Type | Description |
|---|---|---|
| addr | principal | The address to authorize as an assessor |

**Authorization:** Contract owner only.

---

#### `remove-assessor`

```
(remove-assessor (addr principal)) -> (response bool uint)
```

Deactivates an assessor. The record is preserved but marked inactive.

**Parameters**

| Name | Type | Description |
|---|---|---|
| addr | principal | The assessor address to deactivate |

**Authorization:** Contract owner only.

---

#### `set-voting-period`

```
(set-voting-period (blocks uint)) -> (response bool uint)
```

Updates the number of Stacks blocks that define the voting window for future challenges and petitions.

**Parameters**

| Name | Type | Description |
|---|---|---|
| blocks | uint | New voting period length in blocks; must be greater than zero |

**Authorization:** Contract owner only.

---

#### `set-min-stake`

```
(set-min-stake (amount uint)) -> (response bool uint)
```

Updates the minimum micro-STX stake required for citizen registration, filing challenges, and creating petitions.

**Parameters**

| Name | Type | Description |
|---|---|---|
| amount | uint | New minimum stake in micro-STX; must be greater than zero |

**Authorization:** Contract owner only.

---

#### `set-approval-threshold`

```
(set-approval-threshold (pct uint)) -> (response bool uint)
```

Updates the percentage of total vote weight that must vote in favor for a challenge or petition to be approved.

**Parameters**

| Name | Type | Description |
|---|---|---|
| pct | uint | Approval percentage (1–100 inclusive) |

**Authorization:** Contract owner only.

---

#### `set-quorum-threshold`

```
(set-quorum-threshold (pct uint)) -> (response bool uint)
```

Updates the percentage of total registered citizens whose combined vote weight must participate for a result to be valid.

**Parameters**

| Name | Type | Description |
|---|---|---|
| pct | uint | Quorum percentage (1–100 inclusive) |

**Authorization:** Contract owner only.

---

### Citizen Registration and Staking

---

#### `register-citizen`

```
(register-citizen (stake uint)) -> (response bool uint)
```

Registers the transaction sender as a citizen and transfers the specified stake into the contract. The stake must meet or exceed the current minimum. Reputation is initialized at 50.

**Parameters**

| Name | Type | Description |
|---|---|---|
| stake | uint | Amount of micro-STX to stake; must be >= min-stake |

---

#### `add-stake`

```
(add-stake (amount uint)) -> (response bool uint)
```

Transfers additional micro-STX into the contract to increase the caller's stake and therefore their vote weight.

**Parameters**

| Name | Type | Description |
|---|---|---|
| amount | uint | Additional micro-STX to stake; must be greater than zero |

**Authorization:** Caller must be a registered citizen.

---

#### `withdraw-stake`

```
(withdraw-stake (amount uint)) -> (response bool uint)
```

Withdraws a portion of the caller's stake. The remaining balance must not fall below the current minimum stake.

**Parameters**

| Name | Type | Description |
|---|---|---|
| amount | uint | Micro-STX to withdraw; must not reduce balance below min-stake |

**Authorization:** Caller must be a registered citizen.

---

### Property Management

---

#### `register-property`

```
(register-property (parcel-id (string-ascii 64)) (owner principal) (valuation uint)) -> (response uint uint)
```

Registers a new property on-chain with an initial assessed valuation. Returns the internal property ID on success.

**Parameters**

| Name | Type | Description |
|---|---|---|
| parcel-id | string-ascii 64 | External parcel reference string; must be unique across all registered properties |
| owner | principal | The property owner's principal address |
| valuation | uint | Assessed value in micro-STX units; must be greater than zero |

**Authorization:** Active assessors only.

---

#### `update-valuation`

```
(update-valuation (property-id uint) (new-valuation uint)) -> (response bool uint)
```

Updates the assessed valuation of an existing property. Cannot be called while an active challenge exists against the property.

**Parameters**

| Name | Type | Description |
|---|---|---|
| property-id | uint | Internal property ID |
| new-valuation | uint | New assessed value in micro-STX units; must be greater than zero |

**Authorization:** Active assessors only. The property must have no active challenge.

---

### Valuation Challenges

---

#### `file-challenge`

```
(file-challenge
  (property-id        uint)
  (proposed-valuation uint)
  (evidence-hash      (buff 32))
  (rationale          (string-ascii 256))
  (stake-amount       uint))
-> (response uint uint)
```

Files a formal valuation challenge against a registered property. The caller commits a portion of their stake to the challenge. Returns the new challenge ID on success. Only one active challenge may exist per property at a time.

**Parameters**

| Name | Type | Description |
|---|---|---|
| property-id | uint | The ID of the property being challenged |
| proposed-valuation | uint | The valuation the challenger believes is correct; must be greater than zero |
| evidence-hash | buff 32 | SHA-256 hash of the off-chain evidence document |
| rationale | string-ascii 256 | Short written explanation of the challenge |
| stake-amount | uint | Micro-STX to commit; must be >= min-stake and <= caller's available stake |

**Authorization:** Registered citizens only. The caller may not be the property's current assessor.

---

#### `vote-on-challenge`

```
(vote-on-challenge (challenge-id uint) (vote-for bool)) -> (response uint uint)
```

Casts a stake-weighted vote on an active challenge. Returns the vote weight applied. The challenger may not vote on their own challenge.

**Parameters**

| Name | Type | Description |
|---|---|---|
| challenge-id | uint | The challenge to vote on |
| vote-for | bool | true to support the challenge; false to oppose it |

**Authorization:** Registered citizens only. Must not have already voted on this challenge. Must not be the challenger. Voting period must still be open.

---

#### `finalize-challenge`

```
(finalize-challenge (challenge-id uint)) -> (response uint uint)
```

Finalizes a challenge after its voting period has closed. Evaluates quorum and approval thresholds, updates the challenge status, clears the property's active challenge slot, updates the property valuation if approved, and adjusts the challenger's reputation. Returns the new status code.

**Parameters**

| Name | Type | Description |
|---|---|---|
| challenge-id | uint | The challenge to finalize |

**Authorization:** Any caller. The voting period must have ended and the challenge must still be in active status.

---

#### `withdraw-challenge`

```
(withdraw-challenge (challenge-id uint)) -> (response bool uint)
```

Allows the challenger to withdraw their challenge before the voting period ends. Carries a small reputation penalty of -1.

**Parameters**

| Name | Type | Description |
|---|---|---|
| challenge-id | uint | The challenge to withdraw |

**Authorization:** The original challenger only. Voting period must still be open and challenge must be active.

---

### Tax Policy Petitions

---

#### `create-petition`

```
(create-petition
  (title            (string-ascii 128))
  (description      (string-ascii 512))
  (policy-hash      (buff 32))
  (target-reduction uint)
  (stake-amount     uint))
-> (response uint uint)
```

Creates a new tax policy petition. The creator is automatically counted as the first endorser. Returns the new petition ID on success.

**Parameters**

| Name | Type | Description |
|---|---|---|
| title | string-ascii 128 | Short title for the petition |
| description | string-ascii 512 | Summary of the policy change being requested |
| policy-hash | buff 32 | SHA-256 hash of the full off-chain policy document |
| target-reduction | uint | Requested tax rate reduction in basis points (1 = 0.01%, 10000 = 100%); must be between 1 and 10000 inclusive |
| stake-amount | uint | Micro-STX to commit; must be >= min-stake and <= caller's available stake |

**Authorization:** Registered citizens only.

---

#### `sign-petition`

```
(sign-petition (petition-id uint)) -> (response uint uint)
```

Adds a lightweight endorsement signature to an active petition without requiring a stake or weighted vote. Returns the updated total signature count. Any address may sign; registration is not required.

**Parameters**

| Name | Type | Description |
|---|---|---|
| petition-id | uint | The petition to endorse |

**Authorization:** Any caller. The petition must be active and within its voting period. Each address may sign only once.

---

#### `vote-on-petition`

```
(vote-on-petition (petition-id uint) (vote-for bool)) -> (response uint uint)
```

Casts a stake-weighted vote on an active petition. Returns the vote weight applied. The petition creator may not vote on their own petition.

**Parameters**

| Name | Type | Description |
|---|---|---|
| petition-id | uint | The petition to vote on |
| vote-for | bool | true to support the petition; false to oppose it |

**Authorization:** Registered citizens only. Must not have already voted. Must not be the petition creator. Voting period must still be open.

---

#### `finalize-petition`

```
(finalize-petition (petition-id uint)) -> (response uint uint)
```

Finalizes a petition after its voting period has closed. Evaluates quorum and approval thresholds, updates petition status, and adjusts the creator's reputation. Returns the new status code.

**Parameters**

| Name | Type | Description |
|---|---|---|
| petition-id | uint | The petition to finalize |

**Authorization:** Any caller. The voting period must have ended and the petition must still be active.

---

#### `cancel-petition`

```
(cancel-petition (petition-id uint)) -> (response bool uint)
```

Cancels an active petition before its voting period ends. Carries a reputation penalty of -2 for the creator.

**Parameters**

| Name | Type | Description |
|---|---|---|
| petition-id | uint | The petition to cancel |

**Authorization:** Petition creator only. Petition must be active and within its voting period.

---

### Read-Only Functions

| Function | Parameters | Returns | Description |
|---|---|---|---|
| `get-property` | property-id: uint | optional property record | Returns the full property record by internal ID |
| `get-property-by-parcel` | parcel-id: string-ascii 64 | optional property record | Returns the full property record by external parcel ID |
| `get-challenge` | challenge-id: uint | optional challenge record | Returns the full challenge record by ID |
| `get-petition` | petition-id: uint | optional petition record | Returns the full petition record by ID |
| `get-citizen` | addr: principal | optional citizen record | Returns a citizen's full registration record |
| `get-challenge-vote` | challenge-id: uint, voter: principal | optional vote record | Returns a specific voter's record for a challenge |
| `get-petition-vote` | petition-id: uint, voter: principal | optional vote record | Returns a specific voter's record for a petition |
| `get-petition-signature` | petition-id: uint, signer: principal | optional signature record | Returns whether and when a principal signed a petition |
| `is-assessor-active` | addr: principal | bool | Returns true if the address is a currently active assessor |
| `get-citizen-vote-weight` | addr: principal | uint | Returns the calculated vote weight for a citizen based on their stake |
| `is-challenge-voting-open` | challenge-id: uint | bool | Returns true if the challenge is active and within its voting window |
| `is-petition-voting-open` | petition-id: uint | bool | Returns true if the petition is active and within its voting window |
| `get-challenge-summary` | challenge-id: uint | optional summary tuple | Returns a condensed challenge record with vote tallies and status |
| `get-petition-summary` | petition-id: uint | optional summary tuple | Returns a condensed petition record with vote tallies, signatures, and status |
| `get-governance-params` | none | governance tuple | Returns all current governance parameter values and total citizen count |
| `get-contract-stats` | none | stats tuple | Returns current ID counters and total citizen count |

---

## Error Reference

| Constant | Code | Trigger Condition |
|---|---|---|
| ERR-NOT-AUTHORIZED | u100 | Caller lacks required role (owner, assessor, or citizen) |
| ERR-PROPERTY-EXISTS | u101 | A property with the given parcel ID is already registered |
| ERR-PROPERTY-NOT-FOUND | u102 | No property found for the given ID |
| ERR-CHALLENGE-EXISTS | u103 | The property already has an active challenge, or citizen is already registered |
| ERR-CHALLENGE-NOT-FOUND | u104 | No challenge found for the given ID |
| ERR-PETITION-NOT-FOUND | u105 | No petition found for the given ID |
| ERR-ALREADY-VOTED | u106 | The caller has already voted or signed on this item |
| ERR-VOTING-CLOSED | u107 | The voting period has ended |
| ERR-VOTING-OPEN | u108 | The voting period has not yet ended (required for finalization or valuation update) |
| ERR-INVALID-AMOUNT | u109 | A numeric parameter is out of the acceptable range |
| ERR-INSUFFICIENT-STAKE | u110 | The caller's stake is below the required minimum |
| ERR-CHALLENGE-CLOSED | u111 | The challenge is not in active status |
| ERR-PETITION-CLOSED | u112 | The petition is not in active status |
| ERR-INVALID-STATUS | u113 | Reserved for invalid status transitions |
| ERR-SELF-CHALLENGE | u114 | An assessor attempted to challenge their own property valuation |
| ERR-NOT-OWNER | u115 | Action requires ownership of the challenge or petition |
| ERR-ALREADY-FINALIZED | u116 | The challenge or petition has already been finalized or is not active |
| ERR-ZERO-VALUATION | u117 | A valuation of zero was provided |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0.0 or later
- [Node.js](https://nodejs.org/) v18 or later (for integration tests)
- [Git](https://git-scm.com/)

### Install Clarinet

**macOS (Homebrew)**

```bash
brew install clarinet
```

**Linux / WSL**

```bash
curl -L https://github.com/hirosystems/clarinet/releases/latest/download/clarinet-linux-x64.tar.gz | tar xz
sudo mv clarinet /usr/local/bin
```

**Windows**

Download the latest release from [https://github.com/hirosystems/clarinet/releases](https://github.com/hirosystems/clarinet/releases) and add the binary to your PATH.

Verify installation:

```bash
clarinet --version
```

### Clone the Repository

```bash
git clone https://github.com/your-org/assessorx.git
cd assessorx
```

### Project Structure

```
assessorx/
├── contracts/
│   └── assessorx.clar
├── tests/
│   └── assessorx.test.ts
├── Clarinet.toml
└── README.md
```

### Initialize with Clarinet (if starting from scratch)

```bash
clarinet new assessorx
cd assessorx
clarinet contract new assessorx
```

Copy the contract source into `contracts/assessorx.clar`.

---

## Running Tests

Clarinet provides a built-in test runner backed by Deno.

**Check contract syntax and run static analysis**

```bash
clarinet check
```

**Run the full test suite**

```bash
clarinet test
```

**Run tests with verbose output**

```bash
clarinet test --reporter verbose
```

**Launch the interactive REPL for manual exploration**

```bash
clarinet console
```

Inside the REPL you can call contract functions directly. For example:

```
>> (contract-call? .assessorx get-governance-params)
```

To simulate multiple principals in the REPL, use `::set_tx_sender`:

```
>> ::set_tx_sender ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM
>> (contract-call? .assessorx register-citizen u1000000)
```

---

## Deployment

### Testnet Deployment

1. Configure your testnet account in `Clarinet.toml` or export your mnemonic:

   ```bash
   export MNEMONIC="your twelve or twenty-four word seed phrase here"
   ```

2. Ensure your testnet address is funded. Use the [Stacks Testnet Faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet) to obtain test STX.

3. Deploy using the Stacks CLI or Clarinet's deploy command:

   ```bash
   clarinet deployments apply --testnet
   ```

   Or with the Stacks CLI directly:

   ```bash
   stacks-cli deploy \
     --contract-name assessorx \
     --contract-file contracts/assessorx.clar \
     --network testnet \
     --fee 10000
   ```

4. Confirm the deployment by searching for your contract address on the [Hiro Explorer (testnet)](https://explorer.hiro.so/?chain=testnet).

### Mainnet Deployment

1. Ensure your mainnet wallet holds sufficient STX to cover deployment fees.

2. Review all governance defaults in the constants block and confirm they match your intended initial configuration before deploying. Constants cannot be changed after deployment; governance parameters controlled by data variables can be updated by the contract owner post-deployment.

3. Deploy:

   ```bash
   clarinet deployments apply --mainnet
   ```

4. After deployment, immediately call `add-assessor` to whitelist the initial assessor address before any property registration begins.

### Post-Deployment Setup

After deploying to any network, perform the following steps in order using the contract owner's address:

1. **Whitelist assessors**

   ```
   (contract-call? .assessorx add-assessor 'SP_ASSESSOR_ADDRESS)
   ```

2. **Adjust governance parameters if needed**

   ```
   (contract-call? .assessorx set-voting-period u2016)
   (contract-call? .assessorx set-min-stake u2000000)
   (contract-call? .assessorx set-quorum-threshold u15)
   (contract-call? .assessorx set-approval-threshold u60)
   ```

3. **Assessors register initial properties**

   ```
   (contract-call? .assessorx register-property "PARCEL-001" 'SP_OWNER_ADDRESS u5000000000)
   ```

4. **Citizens register and stake to begin participating**

   ```
   (contract-call? .assessorx register-citizen u1000000)
   ```

---

## Security Considerations

- **Evidence is off-chain.** The `evidence-hash` and `policy-hash` fields store SHA-256 hashes. The actual documents must be stored and made available off-chain (e.g., IPFS, Gaia). The contract does not verify content, only that the hash was committed at challenge time.
- **Quorum calculation uses vote weight, not head count.** Quorum is measured against total registered citizens multiplied by the quorum threshold percentage, compared to total accumulated vote weight. Low citizen registration can make quorum trivially achievable.
- **Stake withdrawal during active challenges.** The contract does not freeze a citizen's stake when a challenge or petition is active. A citizen could theoretically withdraw stake after voting to reduce their committed exposure. Integrators should account for this in off-chain tooling.
- **Single active challenge per property.** Only one challenge may be open against a property at a time, preventing challenge flooding.
- **Challenger and creator self-vote restriction.** Challengers cannot vote on their own challenges, and petition creators cannot vote on their own petitions, reducing direct manipulation.
- **Contract owner has broad administrative powers.** The owner can add or remove assessors and change all governance parameters. Deployers should consider a multi-sig or DAO-controlled owner address for production use.
- **Reputation is informational.** The reputation score is on-chain but not currently enforced as a gate for any action. Future versions may use it to restrict participation.

---

## License

This project is released under the MIT License. See `LICENSE` for details.