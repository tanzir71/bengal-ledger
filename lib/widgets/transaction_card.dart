import 'package:flutter/material.dart';
import '../models/transaction.dart';
import '../theme.dart';

class TransactionCard extends StatelessWidget {
  final AppTransaction transaction;
  final VoidCallback? onTap;
  final bool showDetails;

  const TransactionCard({
    super.key, 
    required this.transaction, 
    this.onTap,
    this.showDetails = false,
  });

  @override
  Widget build(BuildContext context) {
    bool isIncome = transaction.type == 'Income';
    bool isManual = transaction.source == 'manual_cod';

    Widget card = Container(
      margin: EdgeInsets.only(bottom: showDetails ? 8 : 12),
      decoration: BoxDecoration(
        color: AppTheme.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: isIncome ? AppTheme.primaryContainer.withOpacity(0.1) : AppTheme.border,
            shape: BoxShape.circle,
          ),
          child: Icon(
            isIncome ? Icons.arrow_downward : Icons.arrow_upward,
            color: isIncome ? AppTheme.primary : AppTheme.neutral,
          ),
        ),
        title: Text(
          transaction.vendorOrWebsite?.isNotEmpty == true 
            ? transaction.vendorOrWebsite! 
            : (transaction.fromSender ?? (isIncome ? 'Received' : 'Sent')),
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                '${transaction.date} • ${transaction.time}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            if (isManual)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.secondary.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'COD',
                  style: TextStyle(fontSize: 10, color: AppTheme.secondary, fontWeight: FontWeight.bold),
                ),
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'SMS',
                  style: TextStyle(fontSize: 10, color: AppTheme.primary, fontWeight: FontWeight.bold),
                ),
              )
          ],
        ),
        trailing: SizedBox(
          width: 80,
          child: Align(
            alignment: Alignment.centerRight,
            child: Text(
              '${isIncome ? '+' : '-'}${transaction.amount.toStringAsFixed(2)}',
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: isIncome ? AppTheme.primary : AppTheme.onSurface,
                fontWeight: FontWeight.bold,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
    );

    if (showDetails && transaction.description != null && transaction.description!.isNotEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          card,
          Padding(
            padding: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
            child: Text(
              transaction.description!,
              style: TextStyle(color: Colors.grey[700], fontSize: 13),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    }
    
    return card;
  }
}
