package com.fintech.model;

import lombok.Builder;
import lombok.Data;

import java.math.BigDecimal;
import java.time.Instant;

@Data
@Builder
public class Transaction {

    private String id;
    private String description;
    private BigDecimal amount;
    private TransactionType type;
    private TransactionStatus status;
    private Instant createdAt;
    private String referenceId;

    public enum TransactionType {
        CREDIT, DEBIT
    }

    public enum TransactionStatus {
        PENDING, COMPLETED, CANCELLED, FAILED
    }
}
