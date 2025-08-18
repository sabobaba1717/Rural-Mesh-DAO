# Rural Mesh DAO

A decentralized autonomous organization for funding and managing long-range WiFi mesh networks in rural areas.

## Overview

Rural Mesh DAO enables communities to collectively fund, govern, and maintain WiFi mesh networks. Members stake STX tokens to join the DAO, propose new network deployments, vote on funding decisions, and earn rewards for operating networks.

## Features

- **DAO Membership**: Join by staking STX tokens, gain voting power proportional to stake
- **Proposal System**: Create funding proposals for new mesh networks
- **Governance Voting**: Vote on proposals with token-weighted voting
- **Network Management**: Register and track mesh network deployments
- **Operator Rewards**: Earn rewards for successfully operating networks
- **Treasury Management**: Collective funding pool for network deployments

## Contract Functions

### Membership Functions

#### `join-dao (stake-amount uint)`
Join the DAO by staking STX tokens.
- **Parameters**: `stake-amount` - Amount of STX to stake
- **Returns**: `(response bool uint)`

#### `leave-dao ()`
Leave the DAO and receive 90% of staked tokens back.
- **Returns**: `(response uint uint)` - Refund amount

### Governance Functions

#### `create-proposal (title description funding-amount target-network)`
Create a new funding proposal for a mesh network.
- **Parameters**:
  - `title` - Proposal title (max 50 chars)
  - `description` - Proposal description (max 200 chars)
  - `funding-amount` - STX amount requested
  - `target-network` - Network name (max 30 chars)
- **Returns**: `(response uint uint)` - Proposal ID

#### `vote-on-proposal (proposal-id support)`
Vote on an active proposal.
- **Parameters**:
  - `proposal-id` - ID of proposal to vote on
  - `support` - `true` for yes, `false` for no
- **Returns**: `(response bool uint)`

#### `execute-proposal (proposal-id)`
Execute a proposal after voting period ends.
- **Parameters**: `proposal-id` - ID of proposal to execute
- **Returns**: `(response bool uint)`

### Network Management Functions

#### `register-network (name location proposal-id)`
Register a new mesh network after proposal passes.
- **Parameters**:
  - `name` - Network name (max 30 chars)
  - `location` - Network location (max 50 chars)
  - `proposal-id` - ID of approved funding proposal
- **Returns**: `(response uint uint)` - Network ID

#### `update-network-status (network-id new-status)`
Update the status of a mesh network (operator only).
- **Parameters**:
  - `network-id` - ID of network to update
  - `new-status` - New status (e.g., "planning", "active", "maintenance")
- **Returns**: `(response bool uint)`

### Rewards Functions

#### `distribute-rewards (network-id reward-amount)`
Distribute rewards to network operator (owner only).
- **Parameters**:
  - `network-id` - ID of network
  - `reward-amount` - STX amount to reward
- **Returns**: `(response bool uint)`

#### `claim-rewards ()`
Claim accumulated operator rewards.
- **Returns**: `(response uint uint)` - Amount claimed

### Read-Only Functions

#### `get-member-info (member)`
Get member information including join height and token balance.

#### `get-proposal-info (proposal-id)`
Get detailed proposal information including votes and status.

#### `get-network-info (network-id)`
Get mesh network details including operator and funding.

#### `get-dao-stats ()`
Get overall DAO statistics including member count and treasury balance.

#### `get-operator-rewards (operator)`
Get pending reward amount for an operator.

#### `has-voted (proposal-id voter)`
Check if a member has voted on a specific proposal.

## Usage Examples

### Joining the DAO
```clarity
(contract-call? .meshdao join-dao u1000000) ;; Stake 1 STX
```

### Creating a Proposal
```clarity
(contract-call? .meshdao create-proposal 
  "Rural Network Alpha" 
  "Deploy mesh network in rural community Alpha serving 50 households"
  u5000000
  "Alpha-Network"
)
```

### Voting on a Proposal
```clarity
(contract-call? .meshdao vote-on-proposal u1 true) ;; Vote yes on proposal 1
```

### Registering a Network
```clarity
(contract-call? .meshdao register-network 
  "Alpha-Network"
  "Rural Community Alpha, County XYZ"
  u1
)
```

## Network Status Values

- `"planning"` - Network is in planning phase
- `"deployment"` - Network hardware is being deployed
- `"testing"` - Network is being tested
- `"active"` - Network is fully operational
- `"maintenance"` - Network is under maintenance
- `"offline"` - Network is temporarily offline

## Security Features

- Member-only proposal creation and voting
- Operator-only network status updates
- Owner-only reward distribution
- Vote locking prevents double voting
- 10% penalty for leaving DAO early

## Development

Built with Clarinet for Stacks blockchain. Compatible with Stacks 2.1+ using updated block info functions.

### Testing
Run tests with Clarinet:
```bash
clarinet test
```

### Deployment
Deploy to testnet:
```bash
clarinet deploy --testnet
```
