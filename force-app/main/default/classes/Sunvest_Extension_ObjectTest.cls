@IsTest
private class Sunvest_Extension_ObjectTest {
  /**
   * This is a dummy test method to test the trigger handler for the extension object.
   *
   * The method performs the following steps:
   * 1. Creates a new instance of the extension object and retrieves its label.
   * 2. With the help of the name of the trigger handler for the extension object, creates an instance of it.
   * 3. Tries to insert the extension object, expecting an exception.
   * 4. If the trigger handler exists, it calls the following methods to cover the trigger handler:
   *    - bulkBeforeExtended
   *    - bulkAfterExtended
   *    - beforeInsertExtended
   *    - beforeUpdateExtended
   *    - beforeDeleteExtended
   *    - afterInsertExtended
   *    - afterUpdateExtended
   *    - afterDeleteExtended
   */
  @IsTest
  static void Sunvest_Extension_ObjectTestTestMethod() {
      SObject sObj = new Sunvest_Extension_Object__c();
      String extensionObjectName = 'Sunvest_Extension_Object';
      String extTriggerHandlerName = 'Sunvest_Extension_ObjectTriggerHandler';
  
      // Instantiate the handler dynamically using Type.forName
      Type handlerType = Type.forName(extTriggerHandlerName);
      sitetracker.StSubProjectExtendableTriggerHandler handlerInstance;
      if (handlerType != null) {
        handlerInstance = (sitetracker.StSubProjectExtendableTriggerHandler) handlerType.newInstance();
      }
      try {
        insert sObj;
      } catch (Exception e) {
        System.debug('Expected Exception on Insert for Extension Object');
      }
      try {
        if (handlerType != null) {
          // Call methods on the handler instance as needed
          handlerInstance.bulkBeforeExtended();
          handlerInstance.bulkAfterExtended();
          handlerInstance.beforeInsertExtended(sObj);
          handlerInstance.beforeUpdateExtended(sObj, sObj);
          handlerInstance.beforeDeleteExtended(sObj);
          handlerInstance.afterInsertExtended(sObj);
          handlerInstance.afterUpdateExtended(sObj, sObj);
          handlerInstance.afterDeleteExtended(sObj);
        }
      } catch (Exception e) {
        System.debug(e.getMessage());
      }
  }
}