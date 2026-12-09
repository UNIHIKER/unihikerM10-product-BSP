# Web Interface API for Unihiker

### Jupyter Switch

**Description:**

- Turn on or off Jupyter, and check its current status.

**Request URL:**

- ` http://xxx/jupyter `

**Request Method:**

- GET

**Parameters:**

| Parameter | Required | Type   | Description                                                  |
| :-------- | :------- | :----- | ------------------------------------------------------------ |
| enable    | No       | string | 'true': Enable jupyter;  'false': Disable jupyter;  No parameter: Check current status |

 **Return Example**

```
{ 
	"status": "enabling", 
	"result": "" 
}
```

 **Return Parameter Description**

| Parameter | Type   | Description                                                  |
| :-------- | :----- | ------------------------------------------------------------ |
| status    | string | Current status of jupyter, 'enabling'：Starting; 'enabled'：Started; 'disabling': Disabling; 'disabled': Disabled |

 **Note**

- To start Jupyter: Send a Get request with 'enable' = 'true' once, then send a Get request without parameters every 1 second, until 'status' = 'enabled' is returned. 
- The same process applies for shutting down Jupyter.

### SIoT Switch

**Description:**

- This interface is used to switch on/off the SIoT service, switch SIoT versions, and to check the current running status and version information of SIoT.

**Request URL:**

- ` http://xxx/siot `

**Request Method:**

- GET

**Parameters:**

| Parameter | Required | Type   | Description                                                  |
| :-------- | :------- | :----- | ------------------------------------------------------------ |
| enable    | No       | string | 'true': Enable siot;  'false': Disable siot;                 |
| version   | No       | string | 'v1': Switch to siot V1 version;  'v2': Switch to siot V2 version |
|           |          |        | No parameter input will return SIoT status and version       |

 **Return Example**

```
{ 
	"status": "enabled", 
	"version": "v1", 
	"result": "" 
}
```

 **Return Parameter Description**

| Parameter | Type   | Description                                                  |
| :-------- | :----- | ------------------------------------------------------------ |
| status    | string | Current status of siot, 'enabling'：Starting; 'enabled'：Started; 'disabling': Disabling; 'disabled': Disabled |
| version   | string | Current version of SIoT, v1：V1 version, v2：V2 version      |
| result    | string | Reserved field, currently not used                           |

 **Note**

- To start siot: Send a Get request with 'enable' = 'true' once, then send a Get request without parameters every 1 second, until 'status' = 'enabled' is returned. 
- The same process applies for shutting down siot.
- To switch versions: Send a Get request with the desired 'version' parameter and 'enable' status once, then send a Get request without parameters every 1 second, until the returned 'version' and 'status' match the user's selection on the webpage. Note: After the version switch is completed, it is recommended to prompt the user with "Version switch completed, please force refresh the page or clear the browser cache after opening the SIoT page for the first time".
- To check the status: Send a Get request without parameters to return the current SIoT version and status.


### Wifi Status Check

**Description:**

- Check the current wifi connection status, if connected, query the SSID and IP address.

**Request URL:**

- ` http://xxx/wifi/status `

**Request Method:**

- GET

**Parameters:**

| Parameter | Required | Type | Description |
| :-------- | :------- | :--- | ----------- |

 **Return Example**

```
{ 
	"status": "connected", 
	"result": "Example-WiFi",
    "ip": "192.168.2.23" 
}
```

 **Return Parameter Description**

| Parameter | Type   | Description                                                  |
| :-------- | :----- | ------------------------------------------------------------ |
| status    | string | Current status of wifi, 'none'：Wifi status checking; 'connected'：Wifi connected;   'unconnected': Wifi not connected |
| result    | string | SSID of wifi, empty string if not connected                  |
| ip        | string | IP address of wifi, empty string if not connected            |

 **Note**

- To check wifi status: Send a Get request without parameters every 3 seconds, until 'status' != 'none' is returned. 

### Wifi Scan

**Description:**

- Scan for wifi routers

**Request URL:**

- ` http://xxx/wifi/scan `

**Request Method:**

- GET

**Parameters:**

| Parameter | Required | Type | Description |
| :-------- | :------- | :--- | ----------- |

 **Return Example**

```
{
	"status": "finish", 
	"result": "Example-WiFi",
    "ip": "192.168.2.23" 
}
```

 **Return Parameter Description**

| Parameter | Type         | Description                                                  |
| :-------- | :----------- | ------------------------------------------------------------ |
| status    | string       | Current status of wifi scan, 'start'：Wifi scan started; 'busy'：Wifi scanning;   'finish': Wifi scan completed |
| ssid      | string array | When 'status' = 'finish', the SSID that wifi scanned, empty array in other cases |
| result    | string       | When scan fails, the value is 'scan failed!'; empty string in normal case |

 **Note**

- To check wifi status: Send a Get request once, receive 'status'='start', then send a Get request without parameters every 1 second, until 'status' = 'finish' is returned, then read the SSID.


### Wifi Connection

**Description:**

- Connect to wifi and check its status.

**Request URL:**

- ` http://xxx/wifi/connect `

**Request Method:**

- GET

**Parameters:**

| Parameter | Required | Type   | Description                                                  |
| :-------- | :------- | :----- | ------------------------------------------------------------ |
| ssid      | No       | string | Wifi SSID; If no parameter, check current status             |
| password  | No       | string | Wifi password; If no parameter, check current status         |
| stop      | No       | string | When this parameter is not present, wifi connection is normal and will try up to 3 times; When this parameter is present and set to 'connecting', stop the current wifi connection; If no parameter, check current status |

 **Return Example**

```
{ 
	"status": "finish", 
	"result": "Connected!,
    IP:192.168.50.34" 
}
```

 **Return Parameter Description**

| Parameter | Type   | Description                                                  |
| :-------- | :----- | ------------------------------------------------------------ |
| status    | string | Current status of wifi connection, 'start'：Wifi connection started; 'busy'：Wifi connecting;   'finish': Wifi connection completed |
| result    | string | Wifi connection result, 'password error!': Wifi password error; 'connect error!': Wifi connection failed; "Connected! IP:192.168.50.34": Wifi connection successful; Other error messages |

 **Note**

- Connection process: Send a Get request with 'ssid' = 'Example-WiFi',  'password' = "YOUR_WIFI_PASSWORD" once, then send a Get request without parameters every 1 second, until 'status' = 'finish' is returned. Read the result.
- To stop the connection process, send a Get request with 'ssid' = 'Example-WiFi',  'password' = "YOUR_WIFI_PASSWORD", 'stop'='connecting' to stop the current connection.


### File Upload

**Description:**

- Upload files to the designated project folder.

**Request URL:**

- ` http://xxx/uploadLabel `

**Request Method:**

- POST

**Parameters:**

| Parameter         | Required | Type   | Description                    |
| :---------------- | :------- | :----- | ------------------------------ |
| FormData:'file'   | Yes      | file   | File to be uploaded            |
| FormData:'folder' | Yes      | string | Target project folder for file |

 **Return Example**

```
{ 
    "status": "uploaded" 
}
```

 **Return Parameter Description**

| Parameter | Type   | Description                           |
| :-------- | :----- | ------------------------------------- |
| status    | string | "uploaded" File uploaded successfully |

 **Note**

- Both parameters are in the same FormData.

### Delete Project Folder

**Description:**

- Delete a project folder.

**Request URL:**

- ` http://xxx/removeLabel `

**Request Method:**

- GET

**Parameters:**

| Parameter | Required | Type   | Description                  |
| :-------- | :------- | :----- | ---------------------------- |
| folder    | Yes      | string | Project folder to be deleted |

 **Return Example**

```
{ 
	"status": "remove Project1 success" 
}
```

 **Return Parameter Description**

| Parameter | Type   | Description                                                  |
| :-------- | :----- | ------------------------------------------------------------ |
| status    | string | "status": "remove Project1 success": Successfully deleted Project1 folder. "status": "remove Project2 fail": Failed to delete Project2 folder. |

 **Note**



