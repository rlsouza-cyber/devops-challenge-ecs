package com.fintech.service;

import com.fintech.exception.InvalidTransactionStateException;
import com.fintech.exception.TransactionNotFoundException;
import com.fintech.model.Transaction;
import com.fintech.model.TransactionRequest;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;

import java.math.BigDecimal;

import static org.assertj.core.api.Assertions.*;

class TransactionServiceTest {

    private TransactionService service;

    @BeforeEach
    void setUp() {
        service = new TransactionService();
        // Injeta @Value manualmente (sem Spring context em unit tests)
        ReflectionTestUtils.setField(service, "maxTransactionAmount", new BigDecimal("100000.00"));
        ReflectionTestUtils.setField(service, "fraudCheckEnabled", false);
    }

    // ── Happy Path ───────────────────────────────────────────────────────────

    @Test
    @DisplayName("Should create CREDIT transaction successfully")
    void createCreditTransaction_success() {
        var request = buildRequest("Salary deposit", new BigDecimal("5000.00"), Transaction.TransactionType.CREDIT);

        Transaction result = service.create(request);

        assertThat(result.getId()).isNotBlank();
        assertThat(result.getStatus()).isEqualTo(Transaction.TransactionStatus.COMPLETED);
        assertThat(result.getAmount()).isEqualByComparingTo("5000.00");
        assertThat(result.getType()).isEqualTo(Transaction.TransactionType.CREDIT);
        assertThat(result.getCreatedAt()).isNotNull();
    }

    @Test
    @DisplayName("Should create DEBIT transaction successfully")
    void createDebitTransaction_success() {
        var request = buildRequest("Grocery purchase", new BigDecimal("150.75"), Transaction.TransactionType.DEBIT);

        Transaction result = service.create(request);

        assertThat(result.getType()).isEqualTo(Transaction.TransactionType.DEBIT);
        assertThat(result.getStatus()).isEqualTo(Transaction.TransactionStatus.COMPLETED);
        assertThat(service.count()).isEqualTo(1);
    }

    @Test
    @DisplayName("Should find transaction by ID")
    void findById_success() {
        var request = buildRequest("Test", BigDecimal.TEN, Transaction.TransactionType.DEBIT);
        Transaction created = service.create(request);

        Transaction found = service.findById(created.getId());

        assertThat(found.getId()).isEqualTo(created.getId());
        assertThat(found.getDescription()).isEqualTo("Test");
    }

    @Test
    @DisplayName("Should list all transactions")
    void findAll_success() {
        service.create(buildRequest("Tx1", BigDecimal.TEN, Transaction.TransactionType.CREDIT));
        service.create(buildRequest("Tx2", BigDecimal.ONE, Transaction.TransactionType.DEBIT));

        var all = service.findAll();

        assertThat(all).hasSize(2);
    }

    @Test
    @DisplayName("Should cancel PENDING/COMPLETED transaction successfully")
    void cancel_success() {
        Transaction created = service.create(
                buildRequest("To be cancelled", new BigDecimal("200.00"), Transaction.TransactionType.DEBIT));

        Transaction cancelled = service.cancel(created.getId());

        assertThat(cancelled.getStatus()).isEqualTo(Transaction.TransactionStatus.CANCELLED);
    }

    // ── Edge Cases & Error Scenarios ─────────────────────────────────────────

    @Test
    @DisplayName("Should throw TransactionNotFoundException when ID not found")
    void findById_notFound() {
        assertThatThrownBy(() -> service.findById("non-existent-id"))
                .isInstanceOf(TransactionNotFoundException.class)
                .hasMessageContaining("non-existent-id");
    }

    @Test
    @DisplayName("Should throw InvalidTransactionStateException when cancelling already-cancelled transaction")
    void cancel_alreadyCancelled() {
        Transaction tx = service.create(
                buildRequest("Dup cancel test", new BigDecimal("50.00"), Transaction.TransactionType.DEBIT));
        service.cancel(tx.getId());

        assertThatThrownBy(() -> service.cancel(tx.getId()))
                .isInstanceOf(InvalidTransactionStateException.class)
                .hasMessageContaining("already cancelled");
    }

    @Test
    @DisplayName("Should generate unique IDs for each transaction")
    void create_uniqueIds() {
        var request = buildRequest("Test", BigDecimal.TEN, Transaction.TransactionType.CREDIT);

        Transaction t1 = service.create(request);
        Transaction t2 = service.create(request);

        assertThat(t1.getId()).isNotEqualTo(t2.getId());
    }

    @Test
    @DisplayName("Should persist referenceId when provided")
    void create_withReferenceId() {
        var request = buildRequest("Pix transfer", new BigDecimal("300.00"), Transaction.TransactionType.DEBIT);
        request.setReferenceId("pix-uuid-123");

        Transaction result = service.create(request);

        assertThat(result.getReferenceId()).isEqualTo("pix-uuid-123");
    }

    // ── Helper ────────────────────────────────────────────────────────────────

    private TransactionRequest buildRequest(String desc, BigDecimal amount, Transaction.TransactionType type) {
        var req = new TransactionRequest();
        req.setDescription(desc);
        req.setAmount(amount);
        req.setType(type);
        return req;
    }
}
