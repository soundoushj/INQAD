import '../ble/ble_central_service.dart';
import '../database/message_dao.dart';
import '../models/emergency_message.dart';
import '../security/encryption_service.dart';
import 'routing_policy.dart';

/// Gives a connected phone only the messages it does not have yet.
class MessageSync {
  final _dao = MessageDao();

  Future<List<EmergencyMessage>> candidates() async =>
      RoutingPolicy.select(await _dao.getAllMessages());

  Future<void> run(
    BleCentralService central,
    List<EmergencyMessage> messages,
    void Function(String) log,
  ) async {
    for (final message in messages) {
      final shortId = message.id.substring(0, 8);
      try {
        var reply = await central.query(message.id);
        if (reply.first == 'NEED') {
          log('Sending $shortId');
          reply = await central.send(message);
        }
        if (reply.first == 'STORED') {
          await _dao.updateMessageStatus(message.id, MessageStatus.stored);
          log('STORED: $shortId');
        } else if (reply.first == 'DELIVERED' &&
            reply.length == 3 &&
            await EncryptionService.verifyReceipt(message.id, reply[2])) {
          await _dao.markDelivered(message.id, reply[2]);
          log('DELIVERED (signature verified): $shortId');
        } else {
          log('Unverified reply ignored for $shortId');
        }
      } on RejectedMessage catch (e) {
        log('Refused $shortId: ${e.reply}');
      }
    }
  }
}
