# ChargeX: Blockchain EV Charging Payments

ChargeX is a transparent blockchain-based system for electric vehicle (EV) charging payments using Clarity smart contracts. The system provides transparent electricity fee tracking, secure payment processing, and automated billing for EV charging sessions.

## Overview

ChargeX consists of two independent smart contracts that work together to provide a complete EV charging payment solution:

- **charging-station.clar**: Manages charging stations, charging sessions, and station operations
- **payment-processor.clar**: Handles payment processing, user balances, and transaction management

## Architecture

### Key Components

1. **Charging Stations**: Physical charging points registered and managed on-chain
2. **Charging Sessions**: Individual charging events with start/end times and energy consumption
3. **Payment Processing**: Secure STX-based payments with transparent fee calculation
4. **User Management**: Account registration and balance management for EV owners

### Core Features

- **Station Registration**: Register and manage EV charging stations
- **Session Management**: Start, monitor, and end charging sessions
- **Transparent Pricing**: Clear electricity rate calculations per kWh
- **Automated Billing**: Automatic charge calculation based on energy consumption
- **Secure Payments**: STX-based payments with escrow functionality
- **Balance Management**: User account balances with deposit and withdrawal capabilities
- **Fee Transparency**: All fees and rates visible on-chain

## Data Models

### Charging Station Contract
- **Variables**: admin, total-stations, base-rate-per-kwh, network-fee-percentage
- **Maps**: 
  - stations (station details, rates, status)
  - sessions (charging session data)
  - station-operators (operator assignments)
- **Read-only Functions**: Station info, session details, rate calculations

### Payment Processor Contract  
- **Variables**: admin, total-processed-payments, minimum-balance
- **Maps**:
  - user-balances (account balances)
  - payment-history (transaction records)
  - pending-payments (escrow transactions)
- **Read-only Functions**: Balance queries, payment status, transaction history

## Workflow

1. **Station Setup**: Operators register charging stations with rates and details
2. **User Registration**: EV owners create accounts and deposit STX for charging
3. **Session Initiation**: Users start charging sessions at registered stations
4. **Real-time Monitoring**: System tracks energy consumption and calculates costs
5. **Session Completion**: Users end sessions and automatic billing occurs
6. **Payment Processing**: Costs deducted from user balance, funds transferred to station operators
7. **Transparent Reporting**: All transactions and fees recorded on-chain

## Key Benefits

- **Transparency**: All rates, fees, and transactions visible on blockchain
- **Automation**: Automated billing and payment processing
- **Security**: Secure STX-based payments with smart contract escrow
- **Flexibility**: Configurable rates per station and time-based pricing
- **Accountability**: Immutable record of all charging sessions and payments

## Technical Specifications

- **Language**: Clarity smart contracts
- **Blockchain**: Stacks blockchain
- **Currency**: STX (Stacks tokens)
- **Architecture**: Independent contracts with no cross-contract calls
- **Pricing**: Configurable per-kWh rates with network fees

## Development

### Setup
```bash
cd ChargeX
clarinet check              # Validate contracts
npm install                 # Install dependencies
npm test                   # Run tests
```

### Contract Deployment
1. Deploy `payment-processor.clar` first
2. Deploy `charging-station.clar` 
3. Configure initial station operators and rates
4. Fund payment processor contract for operations

## Security Considerations

- Admin functions restricted to authorized principals
- Payment escrow prevents double-spending
- Session validation prevents unauthorized usage
- Balance checks ensure sufficient funds before charging
- Rate limits prevent abuse

## Future Enhancements

- Time-based pricing (peak/off-peak rates)
- Loyalty programs and discounts
- Integration with renewable energy certificates
- Cross-network payment support
- Mobile app integration

## License

MIT License